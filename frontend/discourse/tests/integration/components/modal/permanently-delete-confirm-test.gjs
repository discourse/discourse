import { render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import PermanentlyDeleteConfirm from "discourse/components/modal/permanently-delete-confirm";
import ModalContainer from "discourse/components/modal-container";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module(
  "Integration | Component | Modal | PermanentlyDeleteConfirm",
  function (hooks) {
    setupRenderingTest(hooks);

    test("shows the confirmation phrase as plain text", async function (assert) {
      const confirmPhrase = '<i class="injected">Done & "shipped"</i>';

      await render(<template><ModalContainer /></template>);
      this.owner.lookup("service:modal").show(PermanentlyDeleteConfirm, {
        model: { message: "Delete this column?", confirmPhrase },
      });
      await settled();

      assert
        .dom(".permanently-delete-confirm-modal__instruction span")
        .hasText(
          `Please type ${confirmPhrase} below to confirm:`,
          "the phrase is shown literally"
        );
    });

    test("shows a string message as plain text", async function (assert) {
      const message = 'Delete "<b>Done</b>"?';

      await render(<template><ModalContainer /></template>);
      this.owner.lookup("service:modal").show(PermanentlyDeleteConfirm, {
        model: { message, confirmPhrase: "delete" },
      });
      await settled();

      assert
        .dom(".permanently-delete-confirm-modal__message")
        .hasText(message, "markup is shown literally");
    });
  }
);
