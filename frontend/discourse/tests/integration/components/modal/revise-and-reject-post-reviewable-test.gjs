import {
  click,
  fillIn,
  render,
  settled,
  triggerKeyEvent,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import ReviseAndRejectPostReviewable from "discourse/components/modal/revise-and-reject-post-reviewable";
import ModalContainer from "discourse/components/modal-container";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/d-select-helper";
import { i18n } from "discourse-i18n";

const REASON = ".revise-and-reject-reviewable__reason";

async function openModal(context) {
  await render(<template><ModalContainer /></template>);
  context.owner
    .lookup("service:modal")
    .show(ReviseAndRejectPostReviewable, { model: context.model });
  await settled();
}

module(
  "Integration | Component | Modal | ReviseAndRejectPostReviewable | with the new select controls",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
      this.siteSettings.reviewable_revision_reasons =
        "Duplicate|Does not meet posting guidelines";
      this.sent = null;
      this.model = {
        action: { id: "revise_and_reject_post" },
        reviewable: this.owner
          .lookup("service:store")
          .createRecord("reviewable", {
            id: 1,
            type: "ReviewableQueuedPost",
            cooked: "<p>Queued</p>",
            payload: {},
          }),
        performConfirmed: async (_action, data) => (this.sent = data),
      };
    });

    test("the reason is a typeahead named by its label, starting on the custom reason", async function (assert) {
      await openModal(this);

      assert.dom(REASON).hasClass("d-select");
      assert.dom(REASON).hasClass("--typeahead");
      const labelled = document
        .querySelector(
          `${REASON} [aria-labelledby], ${REASON}[aria-labelledby]`
        )
        .getAttribute("aria-labelledby");
      assert
        .dom(`#${labelled}`)
        .hasText(i18n("review.revise_and_reject_post.reason"));
      assert.dSelect(REASON).hasValue("other_reason");
      assert.dom(".revise-and-reject-reviewable__custom-reason").exists();
    });

    test("a configured reason is offered, picked and sent, and keys can't empty it", async function (assert) {
      await openModal(this);

      await dSelect(REASON).open();
      assert
        .dSelect(REASON)
        .hasOptions([
          "Duplicate",
          "Does not meet posting guidelines",
          "other_reason",
        ]);
      assert.dom("[role='option'].--none").doesNotExist("no option empties it");
      await dSelect(REASON).select("Duplicate");
      assert
        .dom(".revise-and-reject-reviewable__custom-reason")
        .doesNotExist("the custom reason goes away");

      const input = `${REASON} .d-select__input`;
      await fillIn(input, "");
      await triggerKeyEvent(input, "keydown", "Backspace");
      await triggerKeyEvent(input, "keydown", "Delete");
      await dSelect(REASON).close();
      assert.dSelect(REASON).hasValue("Duplicate", "keys keep it");

      await click(".revise-and-reject-reviewable .btn-primary");
      assert.strictEqual(this.sent.revise_reason, "Duplicate");
    });
  }
);
