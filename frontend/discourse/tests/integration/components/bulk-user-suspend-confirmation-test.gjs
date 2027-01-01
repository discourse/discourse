import { click, fillIn, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import BulkUserSuspendConfirmation from "discourse/admin/components/bulk-user-suspend-confirmation";
import ModalContainer from "discourse/components/modal-container";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import { publishToMessageBus } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import { i18n } from "discourse-i18n";

module(
  "Integration | Component | BulkUserSuspendConfirmation",
  function (hooks) {
    setupRenderingTest(hooks);

    async function suspend(owner, assert) {
      await render(<template><ModalContainer /></template>);
      owner.lookup("service:modal").show(BulkUserSuspendConfirmation, {
        model: {
          userIds: [1, 2],
          afterBulkAction: () => assert.step("list refreshed"),
        },
      });
      await settled();
      assert.dom(".confirm-suspend").isDisabled();

      const duration = selectKit(".suspend-until .select-kit");
      await duration.expand();
      await duration.selectRowByValue("tomorrow");
      await fillIn("input.suspend-reason", "Spam");
      await fillIn(".suspend-message", "Please stop");
      await click(".confirm-suspend");
    }

    // parity: users.bulk.suspend.progress
    test("names who couldn't be suspended, and refreshes the list on close", async function (assert) {
      pretender.put("/admin/users/suspend-bulk.json", ({ requestBody }) => {
        const { reason, message } = parsePostData(requestBody);
        assert.step(`${reason}: ${message}`);
        return response({});
      });

      await suspend(this.owner, assert);
      assert.verifySteps(["Spam: Please stop"]);

      await publishToMessageBus("/bulk-user-suspend", {
        position: 1,
        total: 2,
        success: true,
        username: "ann",
      });
      await publishToMessageBus("/bulk-user-suspend", {
        position: 2,
        total: 2,
        failed: true,
        username: "bob",
        error: "is an admin",
      });

      assert.dom(".-success").includesText("ann");
      assert.dom(".-error").includesText("is an admin");
      assert
        .dom(".bulk-user-suspend-confirmation__progress")
        .includesText(
          i18n(
            "admin.users.bulk_actions.suspend.confirmation_modal.bulk_suspend_finished"
          )
        )
        .includesText("* bob");

      await click(".d-modal__footer .btn-default");
      assert.verifySteps(["list refreshed"]);
    });

    // parity: users.bulk.suspend.refused
    test("shows a refusal and can be tried again", async function (assert) {
      pretender.put("/admin/users/suspend-bulk.json", () =>
        response(422, { errors: ["Not allowed"] })
      );

      await suspend(this.owner, assert);

      assert.dom(".-error").includesText("Not allowed");
      assert.dom(".confirm-suspend").isEnabled();
    });
  }
);
