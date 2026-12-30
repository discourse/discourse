import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { adminFeatureUrl } from "discourse/tests/helpers/admin-ia-helpers";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import {
  acceptance,
  updateCurrentUser,
} from "discourse/tests/helpers/qunit-helpers";

acceptance("Admin - features for moderators", function (needs) {
  needs.user({ admin: false, moderator: true });
  needs.settings({ navigation_menu: "sidebar" });
  needs.pretender((server, helper) => {
    const savedVisit = (url, item) => ({
      url,
      i18n_key: `admin.new_navigation.registry.items.${item}.name`,
      icon: "link",
      at: new Date(),
    });
    server.get("/admin/features/history.json", () =>
      helper.response({
        visits: [
          savedVisit(adminFeatureUrl("users", "all-users"), "users"),
          savedVisit(adminFeatureUrl("logo", "logo"), "logo"),
        ],
      })
    );
    server.get("/admin/logs/staff_action_logs", () =>
      helper.response({
        staff_action_logs: [],
        extras: { user_history_actions: [] },
      })
    );
    server.get("/admin/features/favorites.json", () =>
      helper.response({
        pages: [
          { url: "/admin/all-settings", title: "All settings", icon: "link" },
        ],
      })
    );
  });

  test("moderators can star a page, with no sidebar filter", async function (assert) {
    await visit(adminFeatureUrl("members"));

    assert.dom(".sidebar-filter").doesNotExist();
    assert
      .dom(
        ".sidebar-section[data-section-name='admin-favorites'] .sidebar-section-header-button"
      )
      .exists();
  });

  test("shows only what moderators can use", async function (assert) {
    await visit(adminFeatureUrl("members"));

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
    assert.deepEqual(
      [...document.querySelectorAll(".admin-feature-card")].map(
        (card) => card.dataset.featureId
      ),
      ["users", "groups"],
      "Members' features moderators can use"
    );
    assert
      .dom(
        ".admin-feature-card[data-feature-id='users'] .admin-feature-card__link"
      )
      .hasAttribute("href", adminFeatureUrl("users", "all-users"));
  });

  test("a feature that lives elsewhere leads back through Moderation", async function (assert) {
    await visit(adminFeatureUrl("users"));

    assert
      .dom(".d-breadcrumbs__item:nth-child(2) a")
      .hasAttribute("href", adminFeatureUrl("moderation"))
      .hasText("Moderation");
  });

  test("a group's page ends its trail with that group", async function (assert) {
    await visit(adminFeatureUrl("members"));

    assert.dom(".d-page-header__title").hasText("Member experience");
    assert.dom(".d-breadcrumbs__item:last-child").hasText("Member experience");
  });

  test("admin-only features and groups send moderators Home", async function (assert) {
    await visit(adminFeatureUrl("logo"));

    assert.strictEqual(currentURL(), "/admin");

    await visit(adminFeatureUrl("appearance"));

    assert.strictEqual(currentURL(), "/admin");
  });

  test("a page under an admin-only tab sends moderators Home", async function (assert) {
    await visit("/admin/config/permalinks/new");

    assert.strictEqual(currentURL(), "/admin");
  });

  [
    "/admin/badges/new",
    "/admin/config/flags/new",
    adminFeatureUrl("badges", "badges/1"),
  ].forEach((url) => {
    test(`moderators go Home from ${url} before it loads`, async function (assert) {
      pretender.get("/admin/badges.json", () => {
        assert.step("badges requested");
        return response({ badges: [] });
      });
      await visit(url);

      assert.strictEqual(currentURL(), "/admin");
      assert.dom(".admin-home").exists();
      assert.verifySteps([]);
    });
  });

  test("an old URL with its section still opens a moderator's page", async function (assert) {
    await visit("/admin/features/moderation/logs-and-screening/staff-actions");

    assert.strictEqual(
      currentURL(),
      adminFeatureUrl("logs-and-screening", "staff-actions")
    );
  });

  // parity: logs.screened-emails.no-email-permission
  // parity: logs.screened-ips.no-ip-permission
  test("screened emails and IPs are tabs only for those who may see them", async function (assert) {
    const tab = (id) =>
      `.admin-feature-item__tab a[href='${adminFeatureUrl("logs-and-screening", id)}']`;
    updateCurrentUser({ can_see_emails: true, can_see_ip: false });
    await visit(adminFeatureUrl("logs-and-screening", "screened-ips"));

    assert.strictEqual(
      currentURL(),
      adminFeatureUrl("logs-and-screening"),
      "its URL shows the feature's other tabs"
    );
    await visit(adminFeatureUrl("logs-and-screening", "staff-actions"));
    assert.dom(tab("screened-emails")).exists();
    assert.dom(tab("screened-ips")).doesNotExist();

    updateCurrentUser({ can_see_emails: false, can_see_ip: true });
    await visit("/admin");
    await visit(adminFeatureUrl("logs-and-screening", "staff-actions"));

    assert.dom(tab("screened-emails")).doesNotExist();
    assert.dom(tab("screened-ips")).exists();
  });

  test("admin-only pages send moderators Home", async function (assert) {
    await visit("/admin/all-settings");

    assert.strictEqual(currentURL(), "/admin");
    assert.dom(".admin-home").exists();
  });

  test("Home is theirs too, with the dashboard one link away", async function (assert) {
    await visit("/admin");

    assert.dom(".admin-home__search").exists();
    assert
      .dom(".sidebar-section-link[data-link-name='admin_ia_home']")
      .hasClass("active");

    await click(".sidebar-section-link[data-link-name='admin_ia_dashboard']");
    assert.strictEqual(
      currentURL(),
      adminFeatureUrl("dashboard", "highlights")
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
