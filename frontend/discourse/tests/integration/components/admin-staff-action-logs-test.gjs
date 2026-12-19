import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminStaffActionLogs from "discourse/admin/components/admin-staff-action-logs";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | AdminStaffActionLogs", function (hooks) {
  setupRenderingTest(hooks);

  test("filters by the action of a log row", async function (assert) {
    const item = {
      id: 7,
      action_name: "suspend_user",
      actionName: "Suspend user",
      created_at: "2026-12-01T00:00:00Z",
    };
    const state = {
      model: { content: [item] },
      userHistoryActions: [],
      filterByAction: (logItem) => assert.step(logItem.action_name),
    };

    await render(
      <template><AdminStaffActionLogs @state={{state}} /></template>
    );

    assert.dom("tr[data-user-history-id='7']").exists();

    await click("tr[data-user-history-id='7'] .staff-logs__filter");

    assert.verifySteps(["suspend_user"]);
  });
});
