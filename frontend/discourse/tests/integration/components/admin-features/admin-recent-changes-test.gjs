import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminRecentChanges from "discourse/admin/components/admin-recent-changes";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

const change = {
  id: 7,
  subject: "title",
  previous_value: "Old",
  new_value: "New",
  acting_user: { username: "sam" },
  created_at: "2026-12-16T10:00:00Z",
};

module("Integration | Component | AdminRecentChanges", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    pretender.get("/admin/config/site_settings.json", () =>
      response({
        site_settings: [{ setting: "title", humanized_name: "Title" }],
      })
    );
  });

  test("lists setting changes and reverts one to its previous value", async function (assert) {
    let reverted;
    pretender.get("/admin/logs/staff_action_logs.json", ({ queryParams }) => {
      assert.strictEqual(queryParams.action_name, "change_site_setting");
      return response({ staff_action_logs: [change] });
    });
    pretender.put("/admin/site_settings/title", ({ requestBody }) => {
      reverted = new URLSearchParams(requestBody).get("title");
      return response({});
    });

    await render(<template><AdminRecentChanges /></template>);

    assert
      .dom("[data-change-id='7'] .--overview")
      .hasAttribute("title", "title");
    assert.dom("[data-change-id='7'] .--overview").includesText("Title");
    assert.dom("[data-change-id='7'] del").hasText("Old");
    assert.dom("[data-change-id='7'] ins").hasText("New");

    await click("[data-change-id='7'] .admin-recent-changes__revert");

    assert.strictEqual(reverted, "Old");
  });

  test("can't revert a secret setting, whose values the log hides", async function (assert) {
    pretender.get("/admin/logs/staff_action_logs.json", () =>
      response({
        staff_action_logs: [
          { ...change, previous_value: "[FILTERED]", new_value: "[FILTERED]" },
        ],
      })
    );

    await render(<template><AdminRecentChanges /></template>);

    assert.dom("[data-change-id='7']").exists();
    assert
      .dom("[data-change-id='7'] .admin-recent-changes__revert")
      .doesNotExist();
  });

  test("says so when there are no changes", async function (assert) {
    pretender.get("/admin/logs/staff_action_logs.json", () =>
      response({ staff_action_logs: [] })
    );

    await render(<template><AdminRecentChanges /></template>);

    assert.dom(".admin-recent-changes__table").doesNotExist();
    assert
      .dom(".admin-recent-changes__empty")
      .includesText(i18n("admin.new_navigation.recent_changes.empty"));
  });
});
