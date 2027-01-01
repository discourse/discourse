import { click, currentURL, triggerKeyEvent, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { tabSettings } from "discourse/tests/helpers/admin-ia-helpers";
import pretender from "discourse/tests/helpers/create-pretender";
import {
  acceptance,
  metaModifier,
} from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

const HOME_REQUESTS = /^\/admin\/(features\/|version_check)/;

const ROOT = ".sidebar-section[data-section-name='admin-root']";

const pressSearchKeys = (target = document) =>
  triggerKeyEvent(target, "keydown", "K", metaModifier);

const requestedPaths = () =>
  pretender.handledRequests.map((request) => request.url.split("?")[0]);

function homeData(needs) {
  needs.pretender((server, helper) => {
    const at = new Date().toISOString();
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { redirects: [] },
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
      .dom("[data-group='recent'] h2 a")
      .hasAttribute("href", "/admin/history");
    assert.dom("[data-group='explore'] .admin-feature-tile").exists();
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

acceptance("Admin - search keys", function (needs) {
  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true, enable_command_center: true });
  homeData(needs);

  const scope = ".command-center__scope-label";

  test("Cmd/Ctrl+K opens the admin's search, also from a text field", async function (assert) {
    await visit("/admin/history");
    await pressSearchKeys();
    assert.dom(scope).hasText(i18n("command_center.scopes.admin"));

    await pressSearchKeys(".command-center-modal input");
    assert.dom(".command-center-modal").doesNotExist("the keys close it too");

    await pressSearchKeys(".d-filter-controls__input");
    assert.dom(scope).exists();
    await pressSearchKeys();

    await visit("/latest");
    await pressSearchKeys();
    assert.dom(".command-center-modal").exists();
    assert.dom(scope).doesNotExist("not limited to the admin elsewhere");
  });

  test("Cmd/Ctrl+/ and the sidebar's search box open the same search", async function (assert) {
    await visit("/admin/history");
    await triggerKeyEvent(document, "keydown", "/", metaModifier);
    assert.dom(scope).hasText(i18n("command_center.scopes.admin"));
    await pressSearchKeys();

    await click(".sidebar-search__input");
    assert.dom(scope).hasText(i18n("command_center.scopes.admin"));
  });
});

acceptance("Admin - search keys, command center off", function (needs) {
  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true });
  homeData(needs);

  test("Cmd/Ctrl+K and Home's search box open the admin's own search", async function (assert) {
    await visit("/admin");
    await pressSearchKeys();
    assert.dom(".admin-search-modal").exists();
    await pressSearchKeys();

    assert
      .dom(".admin-home__search")
      .includesText(i18n("admin.search.instructions"), "no actions there");
    await click(".admin-home__search");
    assert.dom(".admin-search-modal").exists();

    await pressSearchKeys(".admin-search__input-field");
    assert.dom(".admin-search-modal").doesNotExist();

    await visit("/latest");
    await pressSearchKeys();
    assert.dom(".admin-search-modal").doesNotExist("only in the admin");
  });
});

acceptance("Admin - search keys, new navigation off", function (needs) {
  needs.user({ admin: true });
  needs.settings({ enable_command_center: true });

  test("Cmd/Ctrl+K opens the whole command center, as before", async function (assert) {
    await visit("/admin");
    await pressSearchKeys();

    assert.dom(".command-center-modal").exists();
    assert.dom(".command-center__scope-label").doesNotExist();
  });
});

acceptance("Admin - Home, new navigation on, moderator", function (needs) {
  needs.user({ admin: false, moderator: true });
  needs.settings({ admin_new_navigation: true });
  homeData(needs);

  test("moderators get Home and the dashboard too", async function (assert) {
    await visit("/admin");

    assert.dom(".admin-home").exists("shows Home");

    await click(`${ROOT} [data-link-name='admin_dashboard']`);

    assert.strictEqual(
      currentURL(),
      "/admin/features/analytics/dashboard/highlights"
    );
    assert.dom(".db-main").exists("shows the dashboard");
  });

  test("no search without the command center, as admin search is for admins", async function (assert) {
    await visit("/admin");
    assert.dom(".admin-home__search").doesNotExist();

    await pressSearchKeys();
    assert.dom(".admin-search-modal").doesNotExist();
  });
});
