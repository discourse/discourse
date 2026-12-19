import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { tabSettings } from "discourse/tests/helpers/admin-ia-helpers";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

function breadcrumbLabels() {
  return [...document.querySelectorAll(".d-breadcrumbs__item")].map((item) =>
    item.textContent.trim()
  );
}

function historyData(needs) {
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
          { url: "/admin/badges", title: "Badges", icon: "certificate", at },
          {
            url: "/admin/users/list/active",
            title: "Users",
            icon: "users",
            at,
          },
        ],
      })
    );
    server.delete("/admin/features/history.json", () => helper.response({}));
  });
}

acceptance("Admin - History page, new navigation off", function (needs) {
  const permalinkPaths = [];

  needs.user({ admin: true });
  needs.hooks.beforeEach(() => (permalinkPaths.length = 0));
  needs.pretender((server, helper) => {
    server.get("/permalink-check.json", (request) => {
      permalinkPaths.push(request.queryParams.path);
      return helper.response({
        found: false,
        html: "<div class='page-not-found'>not found</div>",
      });
    });
  });

  test("its URL is handled like any unknown admin URL", async function (assert) {
    await visit("/admin/history");

    assert.dom(".page-not-found").exists("not found");
    assert.dom(".admin-history").doesNotExist("no history");
    assert.strictEqual(currentURL(), "/admin/history");
    assert.deepEqual(permalinkPaths, ["/admin/history"], "checks permalinks");
  });
});

acceptance("Admin - History page, new navigation on", function (needs) {
  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true });
  historyData(needs);

  test("lists the pages visited, most used first, and clears them", async function (assert) {
    await visit("/admin/history");

    assert.deepEqual(breadcrumbLabels(), ["Admin", "History"]);
    assert
      .dom(".admin-feature-tile__title")
      .exists({ count: 2 }, "one tile per page");
    assert
      .dom(".admin-feature-tile")
      .hasAttribute("href", "/admin/badges", "most used first");

    await click(".admin-history__clear");

    assert.dom(".admin-feature-tile").doesNotExist("no pages left");
    assert.dom(".admin-history__empty").exists("says it's empty");
  });
});

acceptance(
  "Admin - History page, new navigation on, moderator",
  function (needs) {
    needs.user({ admin: false, moderator: true });
    needs.settings({ admin_new_navigation: true });
    historyData(needs);

    test("moderators can open it", async function (assert) {
      await visit("/admin/history");

      assert.strictEqual(currentURL(), "/admin/history");
      assert.dom(".admin-history").exists("shows the history");
    });
  }
);
