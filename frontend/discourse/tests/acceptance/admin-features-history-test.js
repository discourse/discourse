import { visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

function historyRequests(needs) {
  const requests = [];

  needs.hooks.beforeEach(() => (requests.length = 0));
  needs.pretender((server, helper) => {
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { features: [], tabs: [], redirects: [] },
        adminTabSettings: {},
      })
    );
    server.get("/admin/features/history.json", () => {
      requests.push("GET");
      return helper.response({ visits: [] });
    });
    server.post("/admin/features/history.json", (request) => {
      requests.push(
        Object.fromEntries(new URLSearchParams(request.requestBody))
      );
      return helper.response({});
    });
  });

  return requests;
}

acceptance("Admin - history, new navigation off", function (needs) {
  needs.user({ admin: true });
  const requests = historyRequests(needs);

  test("visits are not recorded", async function (assert) {
    await visit("/admin");
    await visit("/admin/users/list/active");

    assert.deepEqual(requests, []);
  });
});

acceptance("Admin - history, new navigation on", function (needs) {
  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true });
  const requests = historyRequests(needs);

  test("records each new page the admin opens, once in a row", async function (assert) {
    await visit("/admin/features/appearance");
    await visit("/admin/features/appearance");
    await visit("/admin/features/appearance/branding/fonts");

    assert.strictEqual(requests[0], "GET", "loads the history first");
    assert.deepEqual(
      requests.slice(1).map(({ url, title }) => ({ url, title })),
      [
        { url: "/admin/features/appearance", title: "Appearance" },
        {
          url: "/admin/features/appearance/branding/fonts",
          title: "Branding › Fonts",
        },
      ]
    );
  });

  test("does not record the History page itself", async function (assert) {
    await visit("/admin/history");

    assert.deepEqual(requests, ["GET"]);
  });
});
