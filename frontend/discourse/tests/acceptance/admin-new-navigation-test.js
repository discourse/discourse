import { click, currentURL, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { addAdminFeature } from "discourse/lib/admin-ia-plugin-features";
import { AUTO_GROUPS } from "discourse/lib/constants";
import { cloneJSON } from "discourse/lib/object";
import { withPluginApi } from "discourse/lib/plugin-api";
import reportsBulkFixtures from "discourse/tests/fixtures/reports-bulk";
import {
  setupTabSettings,
  translationShortcut,
} from "discourse/tests/helpers/admin-ia-helpers";
import { fillInCodeEditor } from "discourse/tests/helpers/code-editor-helper";
import pretender, {
  fixturesByUrl,
  response,
} from "discourse/tests/helpers/create-pretender";
import {
  acceptance,
  updateCurrentUser,
} from "discourse/tests/helpers/qunit-helpers";

acceptance("Admin - new navigation (spike)", function (needs) {
  needs.user({ admin: true, visibleGroups: [AUTO_GROUPS.admins] });
  setupTabSettings(needs.hooks);
  needs.settings({
    enable_command_center: false,
    navigation_menu: "sidebar",
  });
  needs.pretender((server, helper) => {
    server.get("/admin/search/all.json", () =>
      helper.response({
        settings: [],
        themes_and_components: [],
        reports: [],
        upcoming_changes: [],
      })
    );
    server.get("/admin/config/site_settings.json", () =>
      helper.response({ site_settings: [] })
    );
    server.get("/admin/site_settings.json", () =>
      helper.response({ site_settings: [] })
    );
    server.post("/admin/features/favorites.json", (request) => {
      const page = Object.fromEntries(new URLSearchParams(request.requestBody));
      return helper.response({ pages: [page] });
    });
    server.delete("/admin/features/favorites.json", () =>
      helper.response({ pages: [] })
    );
    server.get("/admin/api/keys", () => helper.response({ keys: [] }));
    server.get("/admin/themes", () =>
      helper.response({
        themes: [
          {
            id: 43,
            name: "Local theme",
            component: false,
            enabled: true,
            supported: true,
            settings: [],
            theme_fields: [],
            child_themes: [],
            parent_themes: [],
          },
        ],
      })
    );
  });

  test("today's page for an embedded tab opens inside the tab", async function (assert) {
    await visit("/admin/api/keys");

    assert.strictEqual(
      currentURL(),
      "/admin/features/developers/api-keys/api-keys"
    );
  });

  test("Fonts and Social logins are today's pages, folded into their tabs", async function (assert) {
    await visit("/admin/features/appearance/branding/fonts");

    assert.dom(".admin-feature-tab .admin-fonts-form").exists();
    assert.dom(".admin-feature-tab__page").doesNotExist("no Manage button");

    await visit("/admin/config/login-and-authentication/authenticators");

    assert.strictEqual(
      currentURL(),
      "/admin/features/login-and-authentication/social-login/discord"
    );
    assert.dom(".admin-feature-tab__page").doesNotExist("no Manage button");
  });

  test("Categories is today's category list, in its tab", async function (assert) {
    pretender.get("/admin/config/category-management/categories", () =>
      response({ categories: [], has_more: false })
    );

    await visit("/admin/config/category-management/all");

    assert.strictEqual(
      currentURL(),
      "/admin/features/spaces/discussion/categories"
    );
    assert.dom(".admin-feature-tab .admin-feature-categories__new").exists();
    assert.dom(".admin-feature-tab .admin-category-management-list").exists();
    assert.dom(".admin-feature-tab__page").doesNotExist("no Manage button");
  });

  // parity: category-management.create-category
  test("Categories' Create category starts the new category flow", async function (assert) {
    updateCurrentUser({ can_create_category: true });
    pretender.get("/admin/config/category-management/categories", () =>
      response({ categories: [], has_more: false })
    );
    pretender.get("/categories/types", () =>
      response({ types: [], counts: {}, name_conflicts: {} })
    );

    await visit("/admin/features/spaces/discussion/categories");
    await click(".admin-feature-categories__new");

    assert.strictEqual(currentURL(), "/new-category/setup");
  });

  test("a user's page lives under the Users tab and leads with the feature's breadcrumbs", async function (assert) {
    await visit("/admin/users/1/eviltrout");

    assert.strictEqual(
      currentURL(),
      "/admin/features/members/users/all-users/1/eviltrout",
      "today's URL redirects"
    );
    assert
      .dom(".sidebar-section-link[data-link-name='admin_ia_section_members']")
      .hasClass("active");
    assert
      .dom(".d-breadcrumbs__item")
      .exists({ count: 3 }, "today's Admin and Users crumbs aren't repeated");
    assert
      .dom(".d-breadcrumbs__item:nth-child(2) a")
      .hasAttribute("href", "/admin/features/members")
      .hasText("Members");
    assert
      .dom(".d-breadcrumbs__item:nth-child(3) a")
      .hasAttribute("href", "/admin/features/members/users");

    assert
      .dom(
        "a[href='/admin/features/members/users/all-users/1/eviltrout/badges']"
      )
      .exists("links to its pages go under the tab too");
  });

  test("an admin URL no page answers is not found", async function (assert) {
    await visit("/admin/no-such-page");

    assert.strictEqual(currentURL(), "/admin/no-such-page");
    assert.dom(".admin-feature-item").doesNotExist();
  });

  test("a badge on the Badges tab opens its form in place", async function (assert) {
    pretender.get("/admin/badges.json", () =>
      response({
        ...cloneJSON(fixturesByUrl["/admin/badges.json"]),
        badge_groupings: [{ id: 5, name: "Other", system: true }],
      })
    );

    await visit("/admin/badges");
    await click(
      '.admin-badge-groupings__badge-toggle:has([data-badge-name="Only icon"])'
    );

    assert.strictEqual(currentURL(), "/admin/features/members/badges/badges");
    assert
      .dom(".admin-badge-groupings__form [data-name='name'] input")
      .hasValue("Only icon");
  });

  test("today's list URLs open their feature tabs", async function (assert) {
    pretender.get("/admin/problem_checks.json", () => response([]));

    await visit("/admin/problem-checks");
    assert.strictEqual(
      currentURL(),
      "/admin/features/advanced/problem-checks/checks"
    );

    await visit("/admin/badges");
    assert.strictEqual(currentURL(), "/admin/features/members/badges/badges");
  });

  // parity: logo.save
  test("Branding › Logo is the logo form", async function (assert) {
    await visit("/admin/config/logo");

    assert.strictEqual(
      currentURL(),
      "/admin/features/appearance/branding/logo"
    );
    assert.dom(".admin-logo-form").exists();
  });

  test("the Users tab keeps its list and filter in the URL", async function (assert) {
    ["new", "staff"].forEach((list) =>
      pretender.get(`/admin/users/list/${list}.json`, (request) => {
        assert.step(`${list} ${request.queryParams.filter}`);
        return response([]);
      })
    );

    await visit("/admin/features/members/users/all-users?list=new&filter=sam");
    await click(".admin-feature-users__lists input[value='staff']");

    assert.strictEqual(
      currentURL(),
      "/admin/features/members/users/all-users?list=staff"
    );
    assert.verifySteps(["new sam", "staff undefined"]);
  });

  test("email log filters in the tab URL are applied", async function (assert) {
    pretender.get("/admin/email-logs/sent.json", (request) => {
      assert.step(request.queryParams.address);
      return response([]);
    });

    await visit(
      "/admin/features/advanced/email-logs/sent?address=sam%40example.com"
    );

    assert.verifySteps(["sam@example.com"]);
  });

  test("today's email logs URL keeps its filters in the tab", async function (assert) {
    pretender.get("/admin/email-logs/sent.json", (request) => {
      assert.step(request.queryParams.address);
      return response([]);
    });

    await visit("/admin/email-logs?address=sam%40example.com");

    assert.verifySteps(["sam@example.com"]);
  });

  test("Features leads to group, section and feature pages", async function (assert) {
    await visit("/admin");

    assert
      .dom(
        ".sidebar-section[data-section-name='admin-features'] .sidebar-section-header"
      )
      .hasText("Features");
    assert
      .dom(".sidebar-section-link[data-link-name='admin_ia_feature_branding']")
      .doesNotExist("features are cards, not sidebar links");

    await click(
      ".sidebar-section-link[data-link-name='admin_ia_section_community']"
    );
    assert.strictEqual(currentURL(), "/admin/features/community");
    assert
      .dom(".admin-feature-card[data-feature-id='composer']")
      .exists("a feature card");

    await click(
      ".admin-feature-card.--section[data-feature-id='moderation'] .admin-feature-card__link"
    );
    assert.strictEqual(currentURL(), "/admin/features/moderation");
    assert
      .dom(".sidebar-section-link[data-link-name='admin_ia_section_community']")
      .hasClass("active");

    await click(
      ".admin-feature-card[data-feature-id='watched-words'] .admin-feature-card__link"
    );
    assert
      .dom(".d-breadcrumbs")
      .hasText(
        /Admin\s*Community\s*Moderation\s*Watched words/,
        "Admin › Community › Moderation › Watched words"
      );
  });

  test("pinned links sit above the sections, outside any section header", async function (assert) {
    await visit("/admin");

    assert
      .dom(
        ".sidebar-section[data-section-name='admin-root'] .sidebar-section-header"
      )
      .doesNotExist();
    assert
      .dom(".sidebar-section-link[data-link-name='admin_ia_home']")
      .hasClass("active", "/admin is Home");

    await click(".sidebar-section-link[data-link-name='admin_ia_dashboard']");
    assert.strictEqual(
      currentURL(),
      "/admin/features/analytics/dashboard/highlights"
    );
  });

  test("section page lists that section's features", async function (assert) {
    await visit("/admin/features/moderation");

    assert.dom(".d-page-header__title").hasText("Moderation");
    assert
      .dom(".admin-feature-card[data-feature-id='trust-levels']")
      .exists("shows the Trust levels tile");
  });

  test("All features can be filtered", async function (assert) {
    await visit("/admin/features");
    assert.true(document.title.startsWith("All features - "));
    assert
      .dom(".admin-feature-list__section")
      .exists({ count: 10 }, "sections with features");

    await fillIn(".admin-feature-list__filter", "watched words");
    assert.dom(".admin-feature-card").exists({ count: 1 });
    assert.dom(".admin-feature-card[data-feature-id='watched-words']").exists();
  });

  test("item page shows tabs with common settings first", async function (assert) {
    await visit("/admin/features/appearance");
    await click(
      ".admin-feature-card[data-feature-id='branding'] .admin-feature-card__link"
    );

    assert.strictEqual(
      currentURL(),
      "/admin/features/appearance/branding/logo"
    );
    assert.dom(".d-page-header__title").hasText("Branding");
    assert.dom(".admin-feature-item__tab").exists({ count: 6 });
    assert
      .dom(".admin-feature-item__tab[data-tab-id='advanced']")
      .exists("an Advanced tab for the settings the others leave out");
    assert.dom(".admin-feature-tab[data-tab-id='logo']").exists();

    await click(".admin-feature-item__tab[data-tab-id='fonts'] a");
    assert.strictEqual(
      currentURL(),
      "/admin/features/appearance/branding/fonts"
    );
  });

  test("a feature's breadcrumbs and title name its section and tab", async function (assert) {
    await visit("/admin/features/appearance/branding/fonts");

    assert
      .dom(".d-breadcrumbs__item")
      .exists({ count: 3 }, "Admin › Appearance › Branding, no Features level");
    assert
      .dom(".d-breadcrumbs__item:nth-child(2) a")
      .hasAttribute("href", "/admin/features/appearance");
    assert.true(document.title.startsWith("Fonts - Branding - "));
  });

  test("a feature named like its group keeps both crumbs", async function (assert) {
    await visit("/admin/features/developers/developer");

    assert.dom(".d-breadcrumbs").hasText("Admin Developer Developer");
  });

  test("a tab named like its feature ends the trail with the feature, once", async function (assert) {
    await visit("/admin/features/members/badges/badges");

    assert.dom(".d-breadcrumbs").hasText("Admin Members Badges");
  });

  test("plugins can add a feature to a section", async function (assert) {
    withPluginApi((api) =>
      api.addAdminFeature({
        section: "spaces",
        item: { id: "polls", name: "Polls", icon: "chart-bar" },
        tabs: [
          { id: "settings", name: "Settings", settings: ["poll_enabled"] },
        ],
      })
    );

    await visit("/admin/features/spaces");
    await click(
      ".admin-feature-card[data-feature-id='polls'] .admin-feature-card__link"
    );

    assert.strictEqual(currentURL(), "/admin/features/spaces/polls/settings");
    assert.dom(".d-page-header__title").hasText("Polls");
  });

  test("a group page opened first leaves out features of turned-off plugins", async function (assert) {
    withPluginApi((api) =>
      api.addAdminFeature({
        section: "community",
        item: { id: "gone", name: "Gone", icon: "bolt", plugin: "gone" },
        tabs: [{ id: "gone", route: "adminPlugins.show.gone", plugin: "gone" }],
      })
    );

    await visit("/admin/features/community");

    assert.dom(".admin-feature-card[data-feature-id='gone']").doesNotExist();
    assert.dom(".admin-feature-card[data-feature-id='composer']").exists();
  });

  test("a report a feature tab opens renders in that feature's header", async function (assert) {
    pretender.get("/admin/reports/bulk", () =>
      response(reportsBulkFixtures["/admin/reports/bulk"])
    );
    withPluginApi((api) =>
      api.addAdminFeature({
        section: "analytics",
        item: { id: "signups-report", name: "Signups", icon: "chart-bar" },
        tabs: [
          {
            id: "report",
            name: "Report",
            route: "adminReport",
            routeModels: ["signups"],
          },
          { id: "settings", name: "Settings", settings: ["title"] },
        ],
      })
    );

    await visit("/admin/features/analytics/reports/reports/signups");

    assert.dom(".d-page-header").exists({ count: 1 });
    assert
      .dom(
        ".admin-feature-item[data-feature-id='signups-report'] .admin-report"
      )
      .exists();
    assert.dom(".d-page-header__title").hasText("Signups");
    assert.dom(".back-button").doesNotExist("the breadcrumbs lead back");
  });

  test("today's dashboard opens in the Dashboard tab", async function (assert) {
    await visit("/admin/dashboard");

    assert.strictEqual(
      currentURL(),
      "/admin/features/analytics/dashboard/highlights"
    );
    assert.dom(".d-page-header").exists({ count: 1 });
    assert
      .dom(".d-page-header__title .admin-feature-item__name")
      .hasText("Dashboard");
    assert
      .dom(".d-page-header__title .admin-feature-moderator-badge")
      .exists("moderators use it too, said next to the title");
    assert
      .dom(".db-actions .db-date-range__trigger")
      .exists("the date range is the tab's action");
    assert.dom(".db-main").exists();
  });

  test("today's backups open in the Backups tab", async function (assert) {
    pretender.get("/admin/backups/status.json", () =>
      response({ is_operation_running: false, allow_restore: true })
    );
    pretender.get("/admin/backups.json", () =>
      response([{ filename: "backup.tar.gz", size: 1024 }])
    );

    await visit("/admin/backups");

    assert.strictEqual(
      currentURL(),
      "/admin/features/advanced/backups/backups"
    );
    assert.dom(".d-page-header").exists({ count: 1 });
    assert.dom(".admin-feature-item .admin-backups__start").exists();
    assert
      .dom(".admin-feature-item .backup-item-row")
      .hasAttribute("data-backup-filename", "backup.tar.gz");
  });

  test("site texts search in their tab, filters in the tab's URL", async function (assert) {
    await visit("/admin/customize/site_texts");

    const tabUrl = "/admin/features/site/localization/site-texts";
    assert.strictEqual(currentURL(), tabUrl);
    assert.dom(".d-page-header").exists({ count: 1 });
    assert.dom(".admin-feature-item .site-text").exists();

    await fillIn(".admin-feature-item .site-text-search", "Test");
    await click(".d-filter-controls__toggle-filters");
    await click("#toggle-overridden");

    assert.strictEqual(currentURL(), `${tabUrl}?overridden=true&q=Test`);
    assert.dom(".site-text:not(.overridden)").doesNotExist();
  });

  // parity: email.appearance.unsaved-changes
  test("email appearance edits in its tab and asks before leaving unsaved", async function (assert) {
    pretender.get("/admin/customize/email_style", () =>
      response({
        email_style: {
          id: "email-style",
          html: "<div>%{email_content}</div>",
          css: "",
        },
      })
    );
    const tabUrl = "/admin/features/site/email-settings/appearance";

    await visit("/admin/customize/email_style/css");
    assert.strictEqual(
      currentURL(),
      `${tabUrl}?field=css`,
      "today's editor opens the tab"
    );
    assert
      .dom(
        ".admin-feature-item .email-styles-editor, .admin-feature-item .code-editor"
      )
      .exists();
    await fillInCodeEditor(".code-editor", "h1 { color: red; }");

    await click(".admin-email-appearance__fields input[value='html']");
    assert.strictEqual(currentURL(), tabUrl, "switching field doesn't ask");

    await click(".sidebar-section-link[data-link-name='admin_ia_home']");
    assert.dom(".dialog-body").exists("leaving with unsaved changes asks");
    await click(".dialog-footer .btn-default");
    assert.strictEqual(currentURL(), tabUrl, "staying keeps the edits");
  });

  test("today's reports list opens in the Reports tab", async function (assert) {
    pretender.get("/admin/reports", () =>
      response({ reports: [{ type: "signups", title: "Signups" }] })
    );

    await visit("/admin/reports");

    assert.strictEqual(
      currentURL(),
      "/admin/features/analytics/reports/reports"
    );
    assert
      .dom(".admin-feature-item .admin-reports-list")
      .includesText("Signups");
  });

  test("a feature that moved section keeps its old URLs", async function (assert) {
    await visit("/admin/features/recognition/badges/settings?filter=x");

    assert.strictEqual(
      currentURL(),
      "/admin/features/members/badges/settings?filter=x"
    );
  });

  test("Navigation and Welcome banner are Interface & layout tabs", async function (assert) {
    await visit("/admin/features/appearance/navigation/settings");

    assert.strictEqual(
      currentURL(),
      "/admin/features/appearance/interface-and-layout/navigation"
    );
    assert
      .dom(".admin-feature-item__tab")
      .exists({ count: 3 }, "Settings, Navigation and Welcome banner");
  });

  test("a section with one feature opens it", async function (assert) {
    await visit("/admin/features/spaces");

    assert.strictEqual(
      currentURL(),
      "/admin/features/spaces/discussion/posting"
    );
    assert.dom(".admin-feature-item__tab").exists({ count: 3 });
  });

  test("a group with no features says so", async function (assert) {
    await visit("/admin/features/monetization");

    assert.dom(".--admin-feature-section-empty").exists();
    assert.dom(".admin-feature-card").doesNotExist();
  });

  test("shortcut tiles go to the canonical item", async function (assert) {
    addAdminFeature(translationShortcut());
    await visit("/admin/features/ai");

    assert
      .dom(
        ".admin-feature-card.--shortcut[data-feature-id='translation'] .admin-feature-card__link"
      )
      .hasAttribute("href", "/admin/features/site/localization/ai-translation");
  });

  test("starring a feature adds it to Favorites in the sidebar", async function (assert) {
    await visit("/admin/features/appearance/branding/fonts");
    await click(".admin-feature-favorite");

    assert
      .dom(".sidebar-section[data-section-name='admin-favorites']")
      .includesText("Branding › Fonts");
  });

  test("a group's page of cards can be starred too", async function (assert) {
    await visit("/admin/features/appearance");
    await click(".admin-feature-favorite");

    assert
      .dom(".sidebar-section[data-section-name='admin-favorites']")
      .includesText("Appearance");
  });

  test("any admin page can be added to Favorites and removed again", async function (assert) {
    await visit("/admin/all-settings");
    assert
      .dom(".admin-favorites-empty-state")
      .exists("says how to add a favorite");

    await click(
      ".sidebar-section[data-section-name='admin-favorites'] .sidebar-section-header-button"
    );

    assert
      .dom(".sidebar-section[data-section-name='admin-favorites']")
      .includesText("All settings");

    await click(
      ".sidebar-section[data-section-name='admin-favorites'] .sidebar-section-hover-button"
    );
    assert
      .dom(
        ".sidebar-section[data-section-name='admin-favorites'] .sidebar-section-link"
      )
      .doesNotExist();
  });

  test("Home greets the admin", async function (assert) {
    await visit("/admin");

    const user = this.owner.lookup("service:current-user");
    assert
      .dom(".admin-home__greeting")
      .includesText(user.name || user.username);
  });

  test("admin search is the command center, not the sidebar", async function (assert) {
    await visit("/admin");
    assert.dom(".sidebar-search").doesNotExist();

    await click(".admin-home__search");
    assert.dom(".command-center-modal").exists("on with the change");

    await fillIn(".command-center__input", "logo");
    await click("[data-command-id='admin-all-settings:logo']");

    assert.strictEqual(currentURL(), "/admin/all-settings?filter=logo");
    assert.dom(".admin-site-settings-filter-controls__input").hasValue("logo");
  });
});

acceptance("Admin - new navigation for moderators", function (needs) {
  needs.user({ admin: false, moderator: true });
  needs.settings({ navigation_menu: "sidebar" });
  needs.pretender((server, helper) => {
    const page = (url, title) => ({ url, title, icon: "link", at: new Date() });
    server.get("/admin/features/history.json", () =>
      helper.response({
        visits: [
          page("/admin/features/members/users/all-users", "Users"),
          page("/admin/features/appearance/branding/logo", "Logo"),
        ],
      })
    );
    server.post("/admin/features/history.json", () => helper.response({}));
    server.get("/admin/features/favorites.json", () =>
      helper.response({ pages: [page("/admin/all-settings", "All settings")] })
    );
  });

  test("moderators can star a page, with no sidebar filter", async function (assert) {
    await visit("/admin/features/members");

    assert.dom(".sidebar-filter").doesNotExist();
    assert
      .dom(
        ".sidebar-section[data-section-name='admin-favorites'] .sidebar-section-header-button"
      )
      .exists();
  });

  test("shows only what moderators can use", async function (assert) {
    await visit("/admin/features/members");

    assert
      .dom(
        ".sidebar-section-link[data-link-name='admin_ia_section_appearance']"
      )
      .doesNotExist();
    assert
      .dom(
        ".sidebar-section-link[data-link-name='admin_ia_feature_logs-and-screening']"
      )
      .exists("Moderation's features, directly");
    assert.dom(".admin-feature-card").exists({ count: 2 }, "Users and Groups");
    assert
      .dom(
        ".admin-feature-card[data-feature-id='users'] .admin-feature-card__link"
      )
      .hasAttribute("href", "/admin/features/members/users");
  });

  test("a feature that lives elsewhere leads back through Moderation", async function (assert) {
    await visit("/admin/features/members/users");

    assert
      .dom(".d-breadcrumbs__item:nth-child(2) a")
      .hasAttribute("href", "/admin/features/moderation")
      .hasText("Moderation");
  });

  test("a group's page ends its trail with that group", async function (assert) {
    await visit("/admin/features/members");

    assert.dom(".d-page-header__title").hasText("Members");
    assert.dom(".d-breadcrumbs__item:last-child").hasText("Members");
  });

  test("admin-only features and groups send moderators Home", async function (assert) {
    await visit("/admin/features/appearance/branding");

    assert.strictEqual(currentURL(), "/admin");

    await visit("/admin/features/appearance");

    assert.strictEqual(currentURL(), "/admin");
  });

  test("admin-only pages send moderators Home", async function (assert) {
    await visit("/admin/all-settings");

    assert.strictEqual(currentURL(), "/admin");
    assert.dom(".admin-home").exists();
  });

  test("Home is theirs too, with the dashboard one link away", async function (assert) {
    await visit("/admin");

    assert.dom(".admin-home__greeting").exists();
    assert
      .dom("[data-group='recent'] .admin-feature-tile__title")
      .hasText("Users", "pages only admins can open stay out");
    assert
      .dom(".sidebar-section-link[data-link-name='admin_ia_home']")
      .hasClass("active");

    await click(".sidebar-section-link[data-link-name='admin_ia_dashboard']");
    assert.strictEqual(
      currentURL(),
      "/admin/features/analytics/dashboard/highlights"
    );
    assert.dom(".d-page-header__title").hasText("Dashboard");
  });

  test("History and Favorites leave out pages only admins can open", async function (assert) {
    await visit("/admin/history");

    assert.strictEqual(currentURL(), "/admin/history");
    const titles = [...document.querySelectorAll(".admin-feature-tile__title")];
    assert.true(titles.some((title) => title.textContent === "Users"));
    assert.false(titles.some((title) => title.textContent === "Logo"));
    assert
      .dom(
        ".sidebar-section[data-section-name='favorites'] .sidebar-section-link"
      )
      .doesNotExist();
  });
});

acceptance("Admin - new navigation with unseen features", function (needs) {
  needs.user({ admin: true, has_unseen_features: true });
  needs.settings({ navigation_menu: "sidebar" });

  // parity: sidebar.whats-new.dot
  test("Home shows a dot while there are unseen features", async function (assert) {
    await visit("/admin");

    assert
      .dom(
        ".sidebar-section-link[data-link-name='admin_ia_home'] .admin-sidebar-nav-link__dot"
      )
      .exists();
    assert
      .dom(
        ".sidebar-section-link[data-link-name='admin_ia_dashboard'] .admin-sidebar-nav-link__dot"
      )
      .doesNotExist();
  });
});

acceptance(
  "Admin - new navigation with unseen features for moderators",
  function (needs) {
    needs.user({ admin: false, moderator: true, has_unseen_features: true });
    needs.settings({ navigation_menu: "sidebar" });

    // parity: sidebar.whats-new.dot
    test("Home shows a dot while there are unseen features", async function (assert) {
      await visit("/admin");

      assert
        .dom(
          ".sidebar-section-link[data-link-name='admin_ia_home'] .admin-sidebar-nav-link__dot"
        )
        .exists();
    });
  }
);
