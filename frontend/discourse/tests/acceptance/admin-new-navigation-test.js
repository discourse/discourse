import { click, currentURL, fillIn, findAll, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { addAdminFeature } from "discourse/lib/admin-ia-plugin-features";
import { AUTO_GROUPS } from "discourse/lib/constants";
import { withPluginApi } from "discourse/lib/plugin-api";
import {
  setupTabSettings,
  stubSiteSettings,
  translationShortcut,
} from "discourse/tests/helpers/admin-ia-helpers";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const tabIds = () =>
  findAll(".admin-feature-item__tab").map((tab) => tab.dataset.tabId);

const sectionIds = () =>
  findAll(".admin-feature-section").map((part) => part.dataset.sectionId);

acceptance("Admin - new navigation (spike)", function (needs) {
  needs.user({ admin: true, visibleGroups: [AUTO_GROUPS.admins] });
  setupTabSettings(needs.hooks, {
    "branding/fonts": { common: ["base_font"] },
    "navigation/settings": { common: ["top_menu"] },
    "permalinks/settings": { common: ["permalink_normalizations"] },
    "tracking-and-seo/analytics": { common: ["ga_universal_tracking_code"] },
    "tracking-and-seo/crawlers": { common: ["blocked_crawler_user_agents"] },
    "tracking-and-seo/search-engines": {
      common: ["allow_index_in_robots_txt"],
    },
  });
  needs.settings({
    admin_new_navigation: true,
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
    server.get("/admin/features/explore.json", () =>
      helper.response({ suggestions: [] })
    );
    server.get("/admin/features/history.json", () =>
      helper.response({ visits: [] })
    );
    server.post("/admin/features/history.json", () => helper.response({}));
    server.get("/admin/features/favorites.json", () =>
      helper.response({ pages: [] })
    );
    server.post("/admin/features/favorites.json", (request) => {
      const page = Object.fromEntries(new URLSearchParams(request.requestBody));
      return helper.response({ pages: [page] });
    });
    server.delete("/admin/features/favorites.json", () =>
      helper.response({ pages: [] })
    );
    server.get("/admin/api/keys", () => helper.response({ keys: [] }));
    server.get("/admin/permalinks.json", () => helper.response([]));
    server.get("/admin/config/colors", () =>
      helper.response({ palettes: [], extras: {} })
    );
    server.get("/admin/customize/robots", () =>
      helper.response({ robots_txt: "User-agent: *", overridden: false })
    );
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

  test("a user's page keeps its URL and leads with the feature's breadcrumbs", async function (assert) {
    await visit("/admin/users/1/eviltrout");

    assert.strictEqual(currentURL(), "/admin/users/1/eviltrout");
    assert
      .dom(".sidebar-section-link[data-link-name='admin_ia_section_people']")
      .hasClass("active");
    assert
      .dom(".d-breadcrumbs__item")
      .exists({ count: 3 }, "today's Admin and Users crumbs aren't repeated");
    assert
      .dom(".d-breadcrumbs__item:nth-child(2) a")
      .hasAttribute("href", "/admin/features/people")
      .hasText("People");
    assert
      .dom(".d-breadcrumbs__item:nth-child(3) a")
      .hasAttribute("href", "/admin/features/people/users");
  });

  test("the Users tab keeps its list and filter in the URL", async function (assert) {
    ["new", "staff"].forEach((list) =>
      pretender.get(`/admin/users/list/${list}.json`, (request) => {
        assert.step(`${list} ${request.queryParams.filter}`);
        return response([]);
      })
    );

    await visit("/admin/features/people/users/all-users?list=new&filter=sam");
    await click(".admin-feature-users__lists input[value='staff']");

    assert.strictEqual(
      currentURL(),
      "/admin/features/people/users/all-users?list=staff"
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

  test("sidebar shows pinned links and a flat Features section", async function (assert) {
    await visit("/admin");

    assert.dom(".sidebar-section[data-section-name='admin-features']").exists();
    assert
      .dom(
        ".sidebar-section-link[data-link-name='admin_ia_section_appearance']"
      )
      .exists();
    assert
      .dom(".sidebar-section-link[data-link-name='admin_ia_all_features']")
      .exists();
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
    assert.strictEqual(currentURL(), "/admin/dashboard");
  });

  test("section page lists that section's features", async function (assert) {
    await visit("/admin");
    await click(
      ".sidebar-section-link[data-link-name='admin_ia_section_appearance']"
    );

    assert.strictEqual(currentURL(), "/admin/features/appearance");
    assert.dom(".d-page-header__title").hasText("Appearance");
    assert
      .dom(".admin-feature-card[data-feature-id='branding']")
      .exists("shows the Branding tile");
  });

  test("All features can be filtered", async function (assert) {
    await visit("/admin/features");
    assert.true(document.title.startsWith("All features - "));
    assert
      .dom(".admin-features__section")
      .exists({ count: 13 }, "sections with features");

    await fillIn(".admin-features__filter", "watched words");
    assert.dom(".admin-feature-card").exists({ count: 1 });
    assert.dom(".admin-feature-card[data-feature-id='watched-words']").exists();
  });

  test("a tool opens on its first list, with Settings last", async function (assert) {
    stubSiteSettings();
    await visit("/admin/features/appearance");
    await click(
      ".admin-feature-card[data-feature-id='branding'] .admin-feature-card__link"
    );

    assert.strictEqual(
      currentURL(),
      "/admin/features/appearance/branding/color-palettes"
    );
    assert.dom(".d-page-header__title").hasText("Branding");
    assert.deepEqual(tabIds(), ["color-palettes", "settings"]);
    assert.dom(".admin-feature-tab[data-tab-id='color-palettes']").exists();

    await click(".admin-feature-item__tab[data-tab-id='settings'] a");
    assert.strictEqual(
      currentURL(),
      "/admin/features/appearance/branding/settings"
    );
    assert.deepEqual(
      sectionIds(),
      ["logo", "fonts"],
      "the former settings tabs are its sections"
    );
    assert
      .dom("[data-section-id='logo'] .row.setting")
      .exists({ count: 3 }, "common and advanced settings, all in place");
  });

  test("a simple feature is one page of settings, without tabs", async function (assert) {
    stubSiteSettings();
    await visit("/admin/features/appearance");
    await click(
      ".admin-feature-card[data-feature-id='navigation'] .admin-feature-card__link"
    );

    assert.strictEqual(currentURL(), "/admin/features/appearance/navigation");
    assert.dom(".admin-feature-item__tab").doesNotExist();
    assert.dom(".admin-feature-sections").exists();
    assert.true(document.title.startsWith("Navigation - "));
  });

  test("a settings area has sections and no tabs", async function (assert) {
    stubSiteSettings();
    await visit("/admin/features/organize-and-publish/tracking-and-seo");

    assert.strictEqual(
      currentURL(),
      "/admin/features/organize-and-publish/tracking-and-seo"
    );
    assert.dom(".admin-feature-item__tab").doesNotExist();
    assert.deepEqual(
      sectionIds(),
      ["analytics", "search-engines", "crawlers", "robots-txt"],
      "the robots.txt editor is its last section"
    );
    assert
      .dom(".admin-feature-toc__link")
      .exists({ count: 4 }, "with a list of its sections");
    assert.dom(".admin-feature-section#robots-txt .robots-txt-input").exists();
  });

  test("an old tab URL lands on the feature page, at the section the tab became", async function (assert) {
    stubSiteSettings();
    await visit(
      "/admin/features/organize-and-publish/tracking-and-seo/crawlers"
    );

    assert.strictEqual(
      this.owner.lookup("service:router").location.getURL(),
      "/admin/features/organize-and-publish/tracking-and-seo#crawlers"
    );
    assert.dom(".admin-feature-section#crawlers").exists();
    assert.dom(".admin-feature-item__tab").doesNotExist();
  });

  test("an old tab URL of a tool lands in its Settings tab", async function (assert) {
    stubSiteSettings();
    await visit("/admin/features/appearance/branding/fonts");

    assert.strictEqual(
      this.owner.lookup("service:router").location.getURL(),
      "/admin/features/appearance/branding/settings#fonts"
    );
    assert.dom(".admin-feature-section#fonts").exists();
  });

  test("an old URL of a tab that moved opens it in its new feature", async function (assert) {
    await visit(
      "/admin/features/organize-and-publish/tracking-and-seo/permalinks"
    );

    assert.strictEqual(
      currentURL(),
      "/admin/features/organize-and-publish/permalinks/permalinks"
    );
  });

  test("Permalinks is a tool: its list with a count, then Settings", async function (assert) {
    pretender.get("/admin/permalinks.json", () => {
      assert.step("permalinks");
      return response([
        { id: 1, url: "old-forum", external_url: "https://example.com" },
        { id: 2, url: "old-blog", external_url: "https://example.com" },
      ]);
    });

    await visit("/admin/features/organize-and-publish/permalinks");
    assert.verifySteps(["permalinks"], "the list is asked for once");

    assert.strictEqual(
      currentURL(),
      "/admin/features/organize-and-publish/permalinks/permalinks"
    );
    assert.deepEqual(tabIds(), ["permalinks", "settings"]);
    assert
      .dom(".admin-feature-item__tab[data-tab-id='permalinks']")
      .hasText("Permalinks (2)");
    assert.dom(".admin-permalink-item").exists({ count: 2 });
  });

  test("a feature's breadcrumbs and title name its section and list", async function (assert) {
    await visit("/admin/features/appearance/branding/color-palettes");

    assert
      .dom(".d-breadcrumbs__item")
      .exists(
        { count: 4 },
        "Admin › Appearance › Branding › Color palettes, no Features level"
      );
    assert
      .dom(".d-breadcrumbs__item:nth-child(2) a")
      .hasAttribute("href", "/admin/features/appearance");
    assert.true(document.title.startsWith("Color palettes - Branding - "));
  });

  test("a feature's switch is one control on its card and its page", async function (assert) {
    stubSiteSettings({
      poll_enabled: { type: "bool", value: "true", default: "true" },
    });
    pretender.put("/admin/site_settings/poll_enabled", () => response({}));
    withPluginApi((api) =>
      api.addAdminFeature({
        section: "talk-together",
        item: {
          id: "polls",
          name: "Polls",
          icon: "chart-bar",
          toggleSetting: "poll_enabled",
        },
        tabs: [
          {
            id: "settings",
            name: "Settings",
            settings: ["poll_enabled", "poll_limit"],
          },
        ],
      })
    );
    const card = ".admin-feature-card[data-feature-id='polls']";

    await visit("/admin/features/talk-together");
    assert.dom(`${card} .d-toggle-switch__checkbox`).hasAria("checked", "true");
    assert
      .dom(`${card} .admin-feature-card__destination`)
      .hasText("2 settings");

    await click(`${card} .d-toggle-switch__checkbox`);
    await click(".dialog-footer .btn-danger");
    assert
      .dom(`${card} .d-toggle-switch__checkbox`)
      .hasAria("checked", "false");

    // A changed setting makes the next navigation a page load, which would
    // take the test page with it.
    this.owner.lookup("service:session").requiresRefresh = false;
    await click(`${card} .admin-feature-card__link`);

    assert.strictEqual(currentURL(), "/admin/features/talk-together/polls");
    assert
      .dom(".admin-feature-status .d-toggle-switch__checkbox")
      .hasAria("checked", "false", "the page shows what the card set");
    assert
      .dom(".admin-feature-status__summary")
      .hasText("2 settings · 1 changed");
    assert
      .dom(".row.setting[data-setting='poll_enabled']")
      .doesNotExist("the switch's setting is not also a row");
    assert.dom(".row.setting[data-setting='poll_limit']").exists();
  });

  test("plugins can add a feature to a section", async function (assert) {
    withPluginApi((api) =>
      api.addAdminFeature({
        section: "talk-together",
        item: { id: "polls", name: "Polls", icon: "chart-bar" },
        tabs: [
          { id: "settings", name: "Settings", settings: ["poll_enabled"] },
        ],
      })
    );

    await visit("/admin/features/talk-together");
    await click(
      ".admin-feature-card[data-feature-id='polls'] .admin-feature-card__link"
    );

    assert.strictEqual(currentURL(), "/admin/features/talk-together/polls");
    assert.dom(".d-page-header__title").hasText("Polls");
  });

  test("a feature whose only page lives elsewhere links to it from its own page", async function (assert) {
    await visit("/admin/features/analytics");
    await click(
      ".admin-feature-card[data-feature-id='dashboard'] .admin-feature-card__link"
    );

    assert.strictEqual(
      currentURL(),
      "/admin/features/analytics/dashboard/highlights"
    );
    assert
      .dom(".admin-feature-tab__page")
      .hasText("Manage Dashboard", "named after the feature");

    await click(".admin-feature-tab__page");
    assert.strictEqual(currentURL(), "/admin/dashboard");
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

  test("a section with one feature opens it", async function (assert) {
    await visit("/admin/features/talk-together");

    assert.strictEqual(
      currentURL(),
      "/admin/features/talk-together/discussion"
    );
    assert.dom(".admin-feature-sections").exists();
  });

  test("a hub finds a feature by a setting placed on it", async function (assert) {
    stubSiteSettings();
    await visit("/admin/features/organize-and-publish");
    assert.dom(".admin-feature-card").exists({ count: 2 });

    await fillIn(".admin-feature-hub__filter", "digest logo");
    assert.dom(".admin-feature-card").doesNotExist("placed on another hub");

    await fillIn(".admin-feature-hub__filter", "permalink normalizations");
    assert
      .dom(".admin-feature-card")
      .exists({ count: 1 }, "matched through its settings");
    assert
      .dom(
        ".admin-feature-card[data-feature-id='permalinks'] .admin-feature-card__match"
      )
      .hasText("permalink normalizations");
  });

  test("shortcut tiles go to the canonical item", async function (assert) {
    addAdminFeature(translationShortcut());
    await visit("/admin/features/ai");

    assert
      .dom(
        ".admin-feature-card.--shortcut[data-feature-id='translation'] .admin-feature-card__link"
      )
      .hasAttribute(
        "href",
        "/admin/features/member-experience/localization/ai-translation"
      );
  });

  test("starring a feature adds it to Favorites in the sidebar", async function (assert) {
    await visit("/admin/features/appearance/branding/color-palettes");
    await click(".admin-feature-favorite");

    assert
      .dom(".sidebar-section[data-section-name='admin-favorites']")
      .includesText("Branding › Color palettes");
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

  test("Home greets the admin and suggests recent pages", async function (assert) {
    await visit("/admin/features/appearance/branding/settings");
    await visit("/admin");

    const user = this.owner.lookup("service:current-user");
    assert
      .dom(".admin-home__greeting")
      .includesText(user.name || user.username);
    assert.dom(".admin-home").includesText("Branding › Settings");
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

acceptance("Admin - new navigation (spike) - change off", function (needs) {
  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: false });
  needs.pretender((server, helper) => {
    server.get("/admin/permalinks.json", () => helper.response([]));
  });

  test("the new pages go to the dashboard", async function (assert) {
    await visit("/admin");

    assert.strictEqual(currentURL(), "/admin");
  });

  test("detail pages keep today's URLs", async function (assert) {
    await visit("/admin/users/1/eviltrout");

    assert.strictEqual(currentURL(), "/admin/users/1/eviltrout");
  });

  test("feature pages and their old tab URLs go to the dashboard", async function (assert) {
    await visit("/admin/features/organize-and-publish/tracking-and-seo");
    assert.strictEqual(currentURL(), "/admin");

    await visit(
      "/admin/features/organize-and-publish/tracking-and-seo/crawlers"
    );
    assert.strictEqual(currentURL(), "/admin");
    assert.dom(".admin-feature-item").doesNotExist();
  });

  test("today's admin pages stay where they are", async function (assert) {
    await visit("/admin/config/permalinks");
    assert.strictEqual(currentURL(), "/admin/config/permalinks");
    assert
      .dom(".sidebar-section[data-section-name='admin-features']")
      .doesNotExist("with today's sidebar");
  });
});

acceptance("Admin - new navigation for moderators", function (needs) {
  needs.user({ admin: false, moderator: true });
  needs.settings({ admin_new_navigation: true, navigation_menu: "sidebar" });
  needs.pretender((server, helper) => {
    const page = (url, title) => ({ url, title, icon: "link", at: new Date() });
    server.get("/admin/features/history.json", () =>
      helper.response({
        visits: [
          page("/admin/features/people/users/all-users", "Users"),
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
    await visit("/admin/features/people");

    assert.dom(".sidebar-filter").doesNotExist();
    assert
      .dom(
        ".sidebar-section[data-section-name='admin-favorites'] .sidebar-section-header-button"
      )
      .exists();
  });

  test("shows only what moderators can use", async function (assert) {
    await visit("/admin/features/people");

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
      .hasAttribute("href", "/admin/features/people/users");
  });

  test("a feature that lives elsewhere leads back through Moderation", async function (assert) {
    await visit("/admin/features/people/users");

    assert
      .dom(".d-breadcrumbs__item:nth-child(2) a")
      .hasAttribute("href", "/admin/features/moderation")
      .hasText("Moderation");
  });

  test("admin-only features send moderators back", async function (assert) {
    await visit("/admin/features/appearance/branding");

    assert.strictEqual(currentURL(), "/admin/features");
  });

  test("admin-only pages send moderators to the dashboard", async function (assert) {
    await visit("/admin/all-settings");

    assert.strictEqual(currentURL(), "/admin");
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
