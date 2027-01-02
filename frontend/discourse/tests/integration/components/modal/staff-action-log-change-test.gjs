import { click, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import StaffActionLogChange from "discourse/admin/components/modal/staff-action-log-change";
import ModalContainer from "discourse/components/modal-container";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module(
  "Integration | Component | Modal | StaffActionLogChange",
  function (hooks) {
    setupRenderingTest(hooks);

    // parity: logs.pbc.staff-actions.change-diff-modal
    test("shows the logged change side by side and closes", async function (assert) {
      pretender.get("/admin/logs/staff_action_logs/7/diff", () =>
        response({
          side_by_side:
            "<table class='diff'><tr><td class='diff-del'>old</td><td class='diff-ins'>new</td></tr></table>",
        })
      );

      await render(<template><ModalContainer /></template>);
      this.owner
        .lookup("service:modal")
        .show(StaffActionLogChange, { model: { staffActionLog: { id: 7 } } });
      await settled();

      assert
        .dom(".history-modal .diff .diff-del")
        .hasText("old", "shows the previous value");
      assert
        .dom(".history-modal .diff .diff-ins")
        .hasText("new", "shows the new value");

      await click(".history-modal .btn-primary");
      assert.dom(".history-modal").doesNotExist("Close closes the modal");
    });
  }
);
