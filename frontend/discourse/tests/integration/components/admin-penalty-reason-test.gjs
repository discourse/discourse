import { fillIn, render, triggerKeyEvent } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminPenaltyReason from "discourse/admin/components/admin-penalty-reason";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/d-select-helper";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import { i18n } from "discourse-i18n";

module("Integration | Component | AdminPenaltyReason", function (hooks) {
  setupRenderingTest(hooks);

  test("reports the reason and the message", async function (assert) {
    const reasons = [];
    const messages = [];
    const changeReason = (value) => reasons.push(value);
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
    await fillIn(".suspend-message", "a message");

    assert.deepEqual(
      reasons,
      ["custom reason", i18n("admin.user.suspend_reasons.combative")],
      "reports the typed and the picked reason"
    );
    assert.deepEqual(messages, ["a message"], "reports the message");
  });
});

module(
  "Integration | Component | AdminPenaltyReason | with the new select controls",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
    });

    for (const [type, titleKey] of [
      ["suspend", "admin.user.suspend_reason_title"],
      ["silence", "admin.user.silence_reason_title"],
    ]) {
      test(`the ${type} reason is a static select named by its title, starting on a custom reason`, async function (assert) {
        const noop = () => {};
        const select = `div.${type}-reason`;

        await render(
          <template>
            <AdminPenaltyReason
              @onChangeMessage={{noop}}
              @onChangeReason={{noop}}
              @penaltyType={{type}}
            />
          </template>
        );

        assert.dom(select).hasClass("d-select");
        assert.dom(select).hasAttribute("role", "combobox");
        assert.dom(select).doesNotHaveClass("--typeahead");
        const labelId = document
          .querySelector(select)
          .getAttribute("aria-labelledby");
        assert.dom(`#${labelId}`).hasText(i18n(titleKey));
        assert.dSelect(select).hasValue("custom");
        assert.dom(`input.${type}-reason`).exists("the custom reason field");
      });
    }

    test("reports the typed and the picked reason, and keys can't empty it", async function (assert) {
      const reasons = [];
      const changeReason = (value) => reasons.push(value);
      const noop = () => {};

      await render(
        <template>
          <AdminPenaltyReason
            @onChangeMessage={{noop}}
            @onChangeReason={{changeReason}}
            @penaltyType="suspend"
          />
        </template>
      );

      await fillIn("input.suspend-reason", "custom reason");
      await dSelect("div.suspend-reason").select("combative");
      assert.dom("input.suspend-reason").doesNotExist("the field goes away");

      await triggerKeyEvent("div.suspend-reason", "keydown", "Backspace");
      await triggerKeyEvent("div.suspend-reason", "keydown", "Delete");
      assert
        .dSelect("div.suspend-reason")
        .hasValue("combative", "keys keep it");

      assert.deepEqual(reasons, [
        "custom reason",
        i18n("admin.user.suspend_reasons.combative"),
      ]);
    });
  }
);
