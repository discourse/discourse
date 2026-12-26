import { click, fillIn, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import BulkUserDeleteConfirmation from "discourse/admin/components/bulk-user-delete-confirmation";
import ModalContainer from "discourse/components/modal-container";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import { publishToMessageBus } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

const KEY = "admin.users.bulk_actions.delete.confirmation_modal";

module(
  "Integration | Component | BulkUserDeleteConfirmation",
  function (hooks) {
    setupRenderingTest(hooks);

    async function openModal(owner, assert) {
      await render(<template><ModalContainer /></template>);
      owner.lookup("service:modal").show(BulkUserDeleteConfirmation, {
        model: {
          userIds: [1, 2],
          afterBulkAction: () => assert.step("list refreshed"),
        },
      });
      await settled();
    }

    // parity: users.bulk.delete.progress
    test("names who couldn't be deleted, and refreshes the list on close", async function (assert) {
      pretender.delete("/admin/users/destroy-bulk.json", ({ requestBody }) => {
        const data = parsePostData(requestBody);
        assert.step(`${data["user_ids[]"].join()} ${data.block_ip_and_email}`);
        return response({});
      });

      await openModal(this.owner, assert);
      assert.dom(".confirm-delete").isDisabled();
      await fillIn(
        ".confirmation-phrase",
        i18n(`${KEY}.confirmation_phrase`, { count: 2 })
      );
      await click(".block-ip-and-email");
      await click(".confirm-delete");
      assert.verifySteps(["1,2 true"]);

      await publishToMessageBus("/bulk-user-delete", {
        position: 1,
        total: 2,
        success: true,
        username: "ann",
      });
      await publishToMessageBus("/bulk-user-delete", {
        position: 2,
        total: 2,
        failed: true,
        username: "bob",
        error: "has too many posts",
      });

      assert.dom(".-success").includesText("ann");
      assert.dom(".-error").includesText("has too many posts");
      assert
        .dom(".bulk-user-delete-confirmation__progress")
        .includesText(i18n(`${KEY}.bulk_delete_finished`))
        .includesText("* bob");

      await click(".d-modal__footer .btn-default");
      assert.verifySteps(["list refreshed"]);
      assert.dom(".d-modal").doesNotExist();
    });

    // parity: users.bulk.delete.refused
    test("shows a refusal and can be tried again", async function (assert) {
      pretender.delete("/admin/users/destroy-bulk.json", () =>
        response(422, { errors: ["Not allowed"] })
      );

      await openModal(this.owner, assert);
      await fillIn(
        ".confirmation-phrase",
        i18n(`${KEY}.confirmation_phrase`, { count: 2 })
      );
      await click(".confirm-delete");

      assert.dom(".-error").includesText("Not allowed");
      assert.dom(".confirm-delete").isEnabled();
    });
  }
);
