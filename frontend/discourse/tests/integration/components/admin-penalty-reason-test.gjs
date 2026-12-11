import { fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminPenaltyReason from "discourse/admin/components/admin-penalty-reason";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import { i18n } from "discourse-i18n";

module("Integration | Component | AdminPenaltyReason", function (hooks) {
  setupRenderingTest(hooks);

  test("reports the reason and the message", async function (assert) {
    const reasons = [];
    const messages = [];
    const changeReason = (text, key) => reasons.push([text, key]);
    const changeMessage = (value) => messages.push(value);

    await render(
      <template>
        <AdminPenaltyReason
          @message="initial message"
          @onChangeMessage={{changeMessage}}
          @onChangeReason={{changeReason}}
          @penaltyType="suspend"
        />
      </template>
    );

    assert.dom(".suspend-message").hasValue("initial message");

    await fillIn("input.suspend-reason", "custom reason");
    await selectKit(".suspend-reason").expand();
    await selectKit(".suspend-reason").selectRowByValue("combative");
    await selectKit(".suspend-reason").expand();
    await selectKit(".suspend-reason").selectRowByValue("custom");
    await fillIn(".suspend-message", "a message");

    assert.deepEqual(
      reasons,
      [
        ["custom reason", null],
        [i18n("admin.user.suspend_reasons.combative"), "combative"],
        ["custom reason", null],
      ],
      "reports the typed reason, or the picked reason with its key"
    );
    assert.deepEqual(messages, ["a message"], "reports the message");
  });
});
