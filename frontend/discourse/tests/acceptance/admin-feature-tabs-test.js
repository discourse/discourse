import { click, currentURL, fillIn, focus, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { AUTO_GROUPS } from "discourse/lib/constants";
import { cloneJSON } from "discourse/lib/object";
import reportsBulkFixtures from "discourse/tests/fixtures/reports-bulk";
import {
  addAdminFeature,
  adminFeatureUrl,
  setupTabSettings,
  stubAdminFeatureRequests,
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
import { i18n } from "discourse-i18n";

acceptance("Admin - features: feature pages and tabs", function (needs) {
  needs.user({ admin: true, visibleGroups: [AUTO_GROUPS.admins] });
  setupTabSettings(needs.hooks);
  needs.settings({ enable_command_center: false, navigation_menu: "sidebar" });
  needs.pretender(stubAdminFeatureRequests);

  test("item page shows tabs with common settings first", async function (assert) {
    await visit(adminFeatureUrl("appearance"));
    await click(
      ".admin-feature-card[data-feature-id='logo'] .admin-feature-card__link"
    );

    assert.strictEqual(currentURL(), adminFeatureUrl("logo", "logo"));
    assert.dom(".d-page-header__title").hasText("Logo");
    assert
      .dom(".admin-feature-item__tab:first-child")
      .hasAttribute("data-tab-id", "logo");
    assert
      .dom(".admin-feature-item__tab[data-tab-id='advanced']")
      .exists("an Advanced tab for the settings the others leave out");
    assert.dom(".admin-feature-tab[data-tab-id='logo']").exists();

    await click(".admin-feature-item__tab[data-tab-id='mobile'] a");
    assert.strictEqual(currentURL(), adminFeatureUrl("logo", "mobile"));
  });

  test("a tab chosen by keyboard keeps the focus", async function (assert) {
    await visit(adminFeatureUrl("logo", "logo"));

    const mobile = ".admin-feature-item__tab[data-tab-id='mobile'] a";
    await focus(mobile);
    await click(mobile);

    assert.dom(mobile).isFocused();
  });

  test("Appearance shows its cards under Themes, Branding and Interface and layout", async function (assert) {
    await visit(adminFeatureUrl("appearance"));

    const parts = [
      ...document.querySelectorAll(".admin-feature-list__section"),
    ];
    assert.deepEqual(
      parts.map((part) =>
        part
          .querySelector(".admin-feature-list__section-title")
          .innerText.trim()
      ),
      ["Themes", "Branding", "Interface and layout"]
    );

    const cards = (part) =>
      [...part.querySelectorAll(".admin-feature-card")].map(
        (card) => card.dataset.featureId
      );
    assert.deepEqual(cards(parts[0]).slice(0, 2), ["themes", "components"]);
    assert.deepEqual(cards(parts[1]), ["logo", "fonts", "color-palettes"]);
    assert.deepEqual(cards(parts[2]).slice(0, 4), [
      "homepage",
      "headers-and-colors",
      "navigation",
      "welcome-banner",
    ]);
  });

  test("a feature's breadcrumbs name its sidebar page, its title the tab", async function (assert) {
    await visit(adminFeatureUrl("logo", "mobile"));

    assert
      .dom(".d-breadcrumbs__item")
      .exists({ count: 3 }, "Admin › Appearance › Logo, no Branding level");
    assert
      .dom(".d-breadcrumbs__item:nth-child(2) a")
      .hasAttribute("href", adminFeatureUrl("appearance"));
    assert.true(document.title.startsWith("Mobile - Logo - "));
  });

  test("a page under a tab is titled by the tab, unless it has its own title", async function (assert) {
    await visit("/admin/features/tracking-and-seo/permalinks/new");
    assert.true(
      document.title.startsWith("Permalinks - Tracking & SEO - Admin - "),
      document.title
    );

    await visit("/admin/features/user-fields/user-fields/new");
    assert.true(
      document.title.startsWith(
        `${i18n("admin.user_fields.new_header")} - Admin - `
      ),
      document.title
    );
  });

  test("a page under a tab ends the trail with that tab", async function (assert) {
    await visit(`${adminFeatureUrl("composer", "form-templates")}/new`);

    assert
      .dom(".d-breadcrumbs")
      .hasText("Admin Member experience Composer Form templates");
    assert
      .dom(".d-breadcrumbs__item:last-child a")
      .hasAttribute("href", adminFeatureUrl("composer", "form-templates"));
  });

  test("a single-tab feature ends the trail with the feature", async function (assert) {
    await visit(adminFeatureUrl("debug"));

    assert.dom(".d-breadcrumbs").hasText("Admin Developer Debug");
  });

  test("a tab named like its feature ends the trail with the feature, once", async function (assert) {
    await visit(adminFeatureUrl("badges", "badges"));

    assert.dom(".d-breadcrumbs").hasText("Admin Member experience Badges");
    assert.true(document.title.startsWith("Badges - Admin - "));

    pretender.get("/admin/api/keys/scopes.json", () =>
      response({ scopes: {} })
    );
    await visit(`${adminFeatureUrl("api-keys", "api-keys")}/new`);

    assert.dom(".d-breadcrumbs").hasText("Admin Developer API keys");
  });

  test("Fonts is today's page, folded into its tab; Social logins open the login page", async function (assert) {
    await visit(adminFeatureUrl("fonts", "fonts"));

    assert.dom(".admin-feature-tab .admin-fonts-form").exists();
    assert.dom(".admin-feature-tab__page").doesNotExist("no Manage button");

    await visit("/admin/config/login-and-authentication/authenticators");

    assert.strictEqual(
      currentURL(),
      "/admin/features/login-and-authentication"
    );
  });

  // parity: logo.save
  test("Logo is the logo form", async function (assert) {
    await visit("/admin/config/logo");

    assert.strictEqual(currentURL(), adminFeatureUrl("logo", "logo"));
    assert.dom(".admin-logo-form").exists();
  });

  test("Categories is today's category list, in its tab", async function (assert) {
    pretender.get("/admin/config/category-management/categories", () =>
      response({ categories: [], has_more: false })
    );

    await visit("/admin/config/category-management/all");

    assert.strictEqual(
      currentURL(),
      adminFeatureUrl("categories", "categories")
    );
    assert.dom(".admin-feature-tab .admin-feature-categories__new").exists();
    assert.dom(".admin-feature-tab .admin-category-management-list").exists();
    assert.dom(".admin-feature-tab__page").doesNotExist("no Manage button");
  });

  // parity: category-management.type.by-url
  test("today's URL for a category type opens the list for that type", async function (assert) {
    this.owner.lookup("service:site").category_types = [
      { id: "ideas", name: "Ideas", available: true, visible: true },
    ];
    pretender.get("/admin/config/category-management/categories", (request) => {
      assert.step(request.queryParams.type);
      return response({ categories: [], has_more: false });
    });

    await visit("/admin/config/category-management/ideas");

    assert.verifySteps(["ideas"]);
    assert.strictEqual(
      currentURL(),
      `${adminFeatureUrl("categories", "categories")}?type=ideas`
    );
  });

  // parity: category-management.create-category
  test("Categories' Add category starts the new category flow", async function (assert) {
    updateCurrentUser({ can_create_category: true });
    pretender.get("/admin/config/category-management/categories", () =>
      response({ categories: [], has_more: false })
    );
    pretender.get("/categories/types", () =>
      response({ types: [], counts: {}, name_conflicts: {} })
    );

    await visit(adminFeatureUrl("categories", "categories"));
    await click(".admin-feature-categories__new");

    assert.strictEqual(currentURL(), "/new-category/setup");
  });

  test("a user's page lives under the Users tab and leads with the feature's breadcrumbs", async function (assert) {
    await visit("/admin/users/1/eviltrout");

    assert.strictEqual(
      currentURL(),
      `${adminFeatureUrl("users", "all-users")}/1/eviltrout`,
      "today's URL redirects"
    );
    assert
      .dom(".sidebar-section-link[data-link-name='admin_ia_section_members']")
      .hasClass("active");
    assert
      .dom(".d-breadcrumbs__item")
      .exists({ count: 4 }, "today's Admin and Users crumbs aren't repeated");
    assert
      .dom(".d-breadcrumbs__item:nth-child(2) a")
      .hasAttribute("href", adminFeatureUrl("members"))
      .hasText("Member experience");
    assert
      .dom(".d-breadcrumbs__item:nth-child(3) a")
      .hasAttribute("href", adminFeatureUrl("users"));
    assert
      .dom(".d-breadcrumbs__item:nth-child(4) a")
      .hasAttribute("href", adminFeatureUrl("users", "all-users"))
      .hasText("All users");

    assert
      .dom(
        `a[href='${adminFeatureUrl("users", "all-users")}/1/eviltrout/badges']`
      )
      .exists("links to its pages go under the tab too");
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

    assert.strictEqual(currentURL(), adminFeatureUrl("badges", "badges"));
    assert
      .dom(".admin-badge-groupings__form [data-name='name'] input")
      .hasValue("Only icon");
  });

  test("the Users tab keeps its list and filter in the URL", async function (assert) {
    ["new", "staff"].forEach((list) =>
      pretender.get(`/admin/users/list/${list}.json`, (request) => {
        assert.step(`${list} ${request.queryParams.filter}`);
        return response([]);
      })
    );
    const tabUrl = adminFeatureUrl("users", "all-users");

    await visit(`${tabUrl}?list=new&filter=sam`);
    await click(".admin-feature-users__lists input[value='staff']");

    assert.strictEqual(currentURL(), `${tabUrl}?list=staff`);
    assert.verifySteps(["new sam", "staff undefined"]);
    assert
      .dom(".admin-feature-tab__page-embed")
      .hasClass("admin-users-list", "the page keeps its styles' scope");
  });

  test("email log filters in the tab URL are applied", async function (assert) {
    pretender.get("/admin/email-logs/sent.json", (request) => {
      assert.step(request.queryParams.address);
      return response([]);
    });

    await visit(
      `${adminFeatureUrl("email-logs", "sent")}?address=sam%40example.com`
    );

    assert.verifySteps(["sam@example.com"]);
  });

  // parity: users.list.opens-clean
  test("a feature's breadcrumb leads to its tabs as cards", async function (assert) {
    await visit(adminFeatureUrl("users", "all-users"));
    await click(`.d-breadcrumbs__item a[href='${adminFeatureUrl("users")}']`);

    assert.strictEqual(currentURL(), adminFeatureUrl("users"));
    assert.dom(".d-page-header__title").includesText("Users");
    assert.dom(".admin-feature-item__tab").doesNotExist();
    assert.deepEqual(
      [...document.querySelectorAll(".admin-feature-card")].map(
        (card) => card.dataset.tabId
      ),
      ["all-users", "settings"]
    );

    await click("[data-tab-id='settings'] .admin-feature-card__link");
    assert.strictEqual(currentURL(), adminFeatureUrl("users", "settings"));
  });

  test("a feature with one tab opens it, and a tab that's gone shows the others", async function (assert) {
    await visit(adminFeatureUrl("tags"));
    assert.strictEqual(currentURL(), adminFeatureUrl("tags", "tags"));

    await visit(adminFeatureUrl("users", "gone"));
    assert.strictEqual(currentURL(), adminFeatureUrl("users"));
  });

  test("opening a list by a link again starts clean", async function (assert) {
    pretender.get("/admin/email-logs/sent.json", () => response([]));
    pretender.get("/admin/groups.json", () => response({ groups: [] }));
    pretender.get("/groups.json", () => response({ groups: [] }));
    const visitAgain = async (item, tab, params, elsewhere) => {
      const url = adminFeatureUrl(item, tab);
      await visit(`${url}?${params}`);
      await visit(elsewhere);
      await visit(url);
      return currentURL().replace(url, "");
    };

    for (const elsewhere of ["/about", adminFeatureUrl("logo", "logo")]) {
      assert.strictEqual(
        await visitAgain(
          "users",
          "all-users",
          "filter=sam&order=created",
          elsewhere
        ),
        ""
      );
      assert.strictEqual(
        await visitAgain("email-logs", "sent", "user=sam", elsewhere),
        ""
      );
      assert.strictEqual(
        await visitAgain("groups", "all-groups", "filter=team", elsewhere),
        ""
      );
    }
  });

  // parity: logs.staff-actions.url-date-range
  test("a link to the staff action log keeps its date range", async function (assert) {
    pretender.get("/admin/logs/staff_action_logs", (request) => {
      assert.step(request.queryParams.start_date);
      return response({
        staff_action_logs: [
          {
            id: 1,
            action_name: "change_site_setting",
            subject: "title",
            created_at: "2026-01-06T00:00:00Z",
            acting_user: { id: 1, username: "admin", avatar_template: "" },
          },
        ],
        extras: { user_history_actions: [] },
      });
    });
    const startDate = "2026-01-05T12:00:00.000Z";

    await visit(
      `/admin/logs/staff_action_logs?startDate=${encodeURIComponent(startDate)}`
    );
    await click(".staff-logs__content .staff-logs__filter[title=title]");

    assert.verifySteps([startDate, startDate]);
    const url = new URL(currentURL(), location.origin);
    assert.strictEqual(
      url.pathname,
      adminFeatureUrl("logs-and-screening", "staff-actions")
    );
    assert.strictEqual(url.searchParams.get("startDate"), startDate);
    assert.strictEqual(
      JSON.parse(url.searchParams.get("filters")).subject,
      "title"
    );
  });

  test("a report a feature tab opens renders in that feature's header", async function (assert) {
    pretender.get("/admin/reports/bulk", () =>
      response(reportsBulkFixtures["/admin/reports/bulk"])
    );
    addAdminFeature({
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
    });

    await visit(`${adminFeatureUrl("reports", "reports")}/signups`);

    assert.dom(".d-page-header").exists({ count: 1 });
    assert
      .dom(
        ".admin-feature-item[data-feature-id='signups-report'] .admin-report"
      )
      .exists();
    assert.dom(".d-page-header__title").hasText("Signups");
    assert.dom(".back-button").doesNotExist("the breadcrumbs lead back");
    assert.true(document.title.startsWith("Report - Signups - Admin - "));
  });

  test("today's dashboard opens in the Dashboard tab", async function (assert) {
    await visit("/admin/dashboard");

    assert.strictEqual(
      currentURL(),
      adminFeatureUrl("dashboard", "highlights")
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

    assert.strictEqual(currentURL(), adminFeatureUrl("backups", "backups"));
    assert.dom(".d-page-header").exists({ count: 1 });
    assert.dom(".admin-feature-item .admin-backups__start").exists();
    assert
      .dom(".admin-feature-item .backup-item-row")
      .hasAttribute("data-backup-filename", "backup.tar.gz");
  });

  test("site texts search in their tab, filters in the tab's URL", async function (assert) {
    await visit("/admin/customize/site_texts");

    const tabUrl = adminFeatureUrl("localization", "site-texts");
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
    const tabUrl = adminFeatureUrl("email-settings", "appearance");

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

    assert.strictEqual(currentURL(), adminFeatureUrl("reports", "reports"));
    assert
      .dom(".admin-feature-item .admin-reports-list")
      .includesText("Signups");
  });
});
