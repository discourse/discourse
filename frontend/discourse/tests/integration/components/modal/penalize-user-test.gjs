import { render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import PenalizeUser from "discourse/admin/components/modal/penalize-user";
import ModalContainer from "discourse/components/modal-container";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { i18n } from "discourse-i18n";

module("Integration | Component | Modal | PenalizeUser", function (hooks) {
  setupRenderingTest(hooks);

  async function openModal(owner, model) {
    await render(<template><ModalContainer /></template>);
    owner.lookup("service:modal").show(PenalizeUser, {
      model: { user: { canSuspend: true, canSilence: true }, ...model },
    });
    await settled();
  }

  for (const [penaltyType, setting, label] of [
    ["suspend", "hide_suspension_reasons", "suspend_reason_label"],
    ["silence", "hide_silencing_reasons", "silence_reason_label"],
  ]) {
    // parity: users.show.penalty.reason-visibility
    test(`${penaltyType} says everyone will see the reason`, async function (assert) {
      this.siteSettings[setting] = false;
      await openModal(this.owner, { penaltyType });

      assert
        .dom(".penalty-reason-visibility")
        .hasHtml(i18n(`admin.user.${label}`));
    });

    // parity: users.show.penalty.reason-visibility
    test(`${penaltyType} says who will see the reason while reasons are hidden`, async function (assert) {
      this.siteSettings[setting] = true;
      await openModal(this.owner, { penaltyType });

      assert
        .dom(".penalty-reason-visibility")
        .hasHtml(
          i18n(`admin.user.${label.replace("_label", "_hidden_label")}`)
        );
    });
  }

  for (const quotes of [true, false]) {
    // parity: users.show.penalty.quotes-post
    test(`the message ${quotes ? "quotes" : "leaves out"} the post with penalty_include_post_message ${quotes ? "on" : "off"}`, async function (assert) {
      this.siteSettings.penalty_include_post_message = quotes;
      await openModal(this.owner, {
        penaltyType: "suspend",
        postId: 1,
        postEdit: "A rude post",
      });

      assert
        .dom("textarea.suspend-message")
        .hasValue(quotes ? /A rude post/ : "");
    });
  }
});
