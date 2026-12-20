import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { tabSettings } from "discourse/tests/helpers/admin-ia-helpers";
import pretender from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

const HOME_REQUESTS =
  /^\/admin\/(features\/|version_check|whats-new|logs\/staff_action_logs|config\/site_settings)/;

const ROOT = ".sidebar-section[data-section-name='admin-root']";

const requestedPaths = () =>
  pretender.handledRequests.map((request) => request.url.split("?")[0]);

function homeData(needs) {
  needs.pretender((server, helper) => {
    const at = new Date().toISOString();
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { features: [], tabs: [], redirects: [] },
        adminTabSettings: tabSettings(),
      })
    );
    server.get("/admin/features/history.json", () =>
      helper.response({
        visits: [
          { url: "/admin/badges", title: "Badges", icon: "certificate", at },
          { url: "/admin", title: "Home", icon: "house", at },
        ],
      })
    );
  });
}

acceptance("Admin - Home, new navigation off", function (needs) {
  needs.user({ admin: true });
  needs.pretender((server, helper) => {
    server.get("/permalink-check.json", () =>
      helper.response({
        found: false,
        html: "<div class='page-not-found'>not found</div>",
      })
    );
  });

  test("/admin is today's dashboard, with no Home requests", async function (assert) {
    await visit("/admin");
    const requested = requestedPaths();

    assert.dom(".db-main").exists("shows the dashboard");
    assert.dom(".admin-home").doesNotExist("no Home");
    assert.deepEqual(
      requested.filter((path) => HOME_REQUESTS.test(path)),
      [],
      "requests nothing for Home or the new navigation"
    );
    assert.true(
      requested.some((path) => path.startsWith("/admin/dashboard")),
      "loads the dashboard as before"
    );
    assert
      .dom(`${ROOT} [data-link-name='admin_home']`)
      .hasText(
        i18n("admin.config.dashboard.title"),
        "the sidebar is as before"
      );
    assert.dom(`${ROOT} [data-link-name='admin_dashboard']`).doesNotExist();
  });

  test("/admin/dashboard is handled like any unknown admin URL", async function (assert) {
    await visit("/admin/dashboard");

    assert.dom(".page-not-found").exists("not found");
    assert.dom(".db-main").doesNotExist("no dashboard");
    assert.strictEqual(currentURL(), "/admin/dashboard");
  });
});

acceptance("Admin - Home, new navigation on", function (needs) {
  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true });
  homeData(needs);

  test("/admin is Home, with the pages used lately", async function (assert) {
    await visit("/admin");

    assert.dom(".admin-home").exists("shows Home");
    assert.dom(".db-main").doesNotExist("not the dashboard");
    assert
      .dom("[data-group='recent'] .admin-feature-tile")
      .exists({ count: 1 }, "leaves out Home itself")
      .hasAttribute("href", "/admin/badges");
    assert
      .dom("[data-group='recent'] .admin-home__view-all")
      .hasAttribute("href", "/admin/history");
    assert
      .dom(".admin-home__recent-changes .admin-home__view-all")
      .hasAttribute("href", "/admin/recent-changes");
    assert.dom(".admin-home__updates").exists();
    assert.dom(".admin-home__support").exists();
    assert
      .dom(`${ROOT} [data-link-name='admin_home']`)
      .hasText(i18n("admin.new_navigation.home.title"));
    assert
      .dom(`${ROOT} [data-link-name='admin_dashboard']`)
      .hasAttribute("href", "/admin/dashboard");
  });

  test("the dashboard moves to Analytics › Dashboard", async function (assert) {
    await visit("/admin/dashboard");

    assert.strictEqual(
      currentURL(),
      "/admin/features/analytics/dashboard/highlights"
    );
    assert.dom(".db-main").exists("shows the dashboard");
    assert.dom(".admin-home").doesNotExist();
  });
});

acceptance("Admin - Home, new navigation on, moderator", function (needs) {
  needs.user({ admin: false, moderator: true });
  needs.settings({ admin_new_navigation: true });
  homeData(needs);

  test("moderators get Home and the dashboard too", async function (assert) {
    await visit("/admin");

    assert.dom(".admin-home").exists("shows Home");
    assert.dom(".admin-home__updates").exists();
    assert
      .dom(".admin-home__recent-changes")
      .doesNotExist("no setting changes");
    assert.false(
      requestedPaths().includes("/admin/logs/staff_action_logs.json"),
      "doesn't ask for them"
    );

    await click(`${ROOT} [data-link-name='admin_dashboard']`);

    assert.strictEqual(currentURL(), "/admin/dashboard");
    assert.dom(".db-main").exists("shows the dashboard");
  });
});
