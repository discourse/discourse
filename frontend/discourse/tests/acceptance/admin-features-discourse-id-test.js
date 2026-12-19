import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const OLD = "/admin/config/login-and-authentication/discourse-id";
const TAB = "/admin/features/login-and-authentication/discourse-id/settings";

function discourseId(needs, state) {
  needs.hooks.beforeEach(() => {
    state.saved = [];
  });
  needs.pretender((server, helper) => {
    server.get(OLD, () =>
      helper.response({
        enabled: false,
        configured: true,
        stats: { total_users: 12, signups_30_days: 3, logins_30_days: 7 },
      })
    );
    server.put(`${OLD}/settings`, (request) => {
      state.saved.push(request.requestBody);
      return helper.response({ success: "OK" });
    });
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { features: [], tabs: [], redirects: [] },
        adminTabSettings: {},
      })
    );
  });
}

acceptance(
  "Admin - Discourse ID feature, new navigation off",
  function (needs) {
    needs.user({ admin: true });
    discourseId(needs, {});

    test("today's Discourse ID page stays", async function (assert) {
      await visit(OLD);

      assert.strictEqual(currentURL(), OLD);
      assert.dom(".discourse-id-stats__value").hasText("12");
      assert.dom(".admin-feature-tab").doesNotExist();
    });
  }
);

acceptance("Admin - Discourse ID feature, new navigation on", function (needs) {
  const state = {};

  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true });
  discourseId(needs, state);

  test("the Settings tab shows the Discourse ID card in place", async function (assert) {
    await visit(TAB);

    assert.strictEqual(currentURL(), TAB);
    assert.dom(".admin-feature-tab__page").doesNotExist();
    assert
      .dom(
        ".admin-feature-tab[data-tab-id='settings'] .discourse-id-stats__value"
      )
      .exists({ count: 3 })
      .hasText("12");

    await click(".discourse-id-header .d-toggle-switch__checkbox");

    assert.deepEqual(state.saved, ["enabled=true"]);
  });

  test("today's Discourse ID URL opens the tab", async function (assert) {
    await visit(OLD);

    assert.strictEqual(currentURL(), TAB);
    assert.dom(".admin-feature-tab .discourse-id-admin").exists();
  });
});
