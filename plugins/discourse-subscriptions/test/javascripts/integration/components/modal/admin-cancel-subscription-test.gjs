import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import ModalContainer from "discourse/components/modal-container";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import AdminCancelSubscription from "discourse/plugins/discourse-subscriptions/discourse/components/modal/admin-cancel-subscription";

module(
  "Integration | Component | Modal | AdminCancelSubscription",
  function (hooks) {
    setupRenderingTest(hooks);

    // parity: plugin-subscriptions.subscriptions.cancel-modal
    test("confirming passes the subscription and the refund choice", async function (assert) {
      const calls = [];
      const subscription = { id: "sub_1" };
      const model = {
        subscription,
        cancelSubscription: (args) => calls.push(args),
      };
      const modal = this.owner.lookup("service:modal");

      await render(<template><ModalContainer /></template>);

      modal.show(AdminCancelSubscription, { model });
      await click(".d-modal .btn-danger");

      await click(".d-modal input[type='checkbox']");
      await click(".d-modal .btn-danger");

      assert.strictEqual(
        calls[0].subscription,
        subscription,
        "passes the subscription"
      );
      assert.notStrictEqual(calls[0].refund, true, "refund is off by default");
      assert.true(calls[1].refund, "refund is on once the box is ticked");
    });
  }
);
