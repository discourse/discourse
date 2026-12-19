import { currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { tabSettings } from "discourse/tests/helpers/admin-ia-helpers";
import pretender from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const requestedPaths = () =>
  pretender.handledRequests.map((request) => request.url.split("?")[0]);

function breadcrumbLabels() {
  return [...document.querySelectorAll(".d-breadcrumbs__item")].map((item) =>
    item.textContent.trim()
  );
}

function changesData(needs) {
  needs.pretender((server, helper) => {
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { features: [], tabs: [], redirects: [] },
        adminTabSettings: tabSettings(),
      })
    );
    server.get("/admin/logs/staff_action_logs.json", () =>
      helper.response({
        staff_action_logs: [
          {
            id: 7,
            subject: "title",
            previous_value: "Old",
            new_value: "New",
            acting_user: { username: "sam" },
            created_at: new Date().toISOString(),
          },
        ],
      })
    );
    server.get("/admin/config/site_settings.json", () =>
      helper.response({
        site_settings: [{ setting: "title", humanized_name: "Title" }],
      })
    );
  });
}

acceptance("Admin - Recent changes page, new navigation off", function (needs) {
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
    await visit("/admin/recent-changes");

    assert.dom(".page-not-found").exists("not found");
    assert.dom(".admin-recent-changes").doesNotExist("no changes");
    assert.strictEqual(currentURL(), "/admin/recent-changes");
    assert.deepEqual(
      permalinkPaths,
      ["/admin/recent-changes"],
      "checks permalinks"
    );
    assert.false(
      requestedPaths().includes("/admin/logs/staff_action_logs.json"),
      "doesn't load the log"
    );
  });
});

acceptance("Admin - Recent changes page, new navigation on", function (needs) {
  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true });
  changesData(needs);

  test("lists setting changes by name", async function (assert) {
    await visit("/admin/recent-changes");

    assert.deepEqual(breadcrumbLabels(), ["Admin", "Recent changes"]);
    assert
      .dom(".admin-recent-changes [data-change-id='7'] .--overview")
      .includesText("Title")
      .hasAttribute("title", "title");
    assert
      .dom("[data-change-id='7'] .admin-recent-changes__revert")
      .exists("can revert");
  });
});

acceptance(
  "Admin - Recent changes page, new navigation on, moderator",
  function (needs) {
    needs.user({ admin: false, moderator: true });
    needs.settings({ admin_new_navigation: true });
    changesData(needs);

    test("moderators are sent to Home", async function (assert) {
      await visit("/admin/recent-changes");

      assert.strictEqual(currentURL(), "/admin");
      assert.dom(".admin-recent-changes").doesNotExist();
      assert.false(
        requestedPaths().includes("/admin/logs/staff_action_logs.json"),
        "doesn't load the log"
      );
    });
  }
);
