import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import GrantBotRole from "discourse/admin/components/modal/grant-bot-role";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { i18n } from "discourse-i18n";

module("Integration | Component | GrantBotRole", function (hooks) {
  setupRenderingTest(hooks);

  for (const role of ["admin", "moderator"]) {
    // parity: users.pbc.grant-bot-role-modal
    test(`explains the ${role} role before its grant controls`, async function (assert) {
      const model = {
        bot: { id: -12, username: "bot" },
        role,
        oneTimeKeyVisible: true,
      };
      await render(
        <template><GrantBotRole @inline={{true}} @model={{model}} /></template>
      );
      assert
        .dom(".grant-bot-role-modal .form-kit > .alert-info:first-child")
        .includesText(
          i18n(`admin.bot_roles.consequence.${role}`, { username: "bot" }),
          "the role permissions appear first"
        );
    });
  }

  // parity: users.pbc.grant-bot-role-modal
  test("shows controls and warnings corresponding to the selected timeframe", async function (assert) {
    const model = {
      bot: { id: -12, username: "bot" },
      role: "admin",
      activeKeys: 1,
    };
    await render(
      <template><GrantBotRole @inline={{true}} @model={{model}} /></template>
    );

    assert.false(
      formKit().hasField("ends_at"),
      "presets don't need a custom date"
    );
    await formKit().field("timeframe").select("custom");
    assert
      .dom('input[type="datetime-local"]')
      .exists("custom grants show a date and time field");
    assert
      .dom('[data-name="ends_at"] .form-kit__container-optional')
      .doesNotExist("a custom deadline is not optional");
    assert
      .dom(".form-kit__container-description")
      .includesText(
        Intl.DateTimeFormat().resolvedOptions().timeZone,
        "the selected timezone is shown"
      );

    await formKit().field("timeframe").select("forever");
    assert.false(
      formKit().hasField("ends_at"),
      "changing to forever hides the custom date"
    );
    assert
      .dom(".alert-warning")
      .includesText(
        i18n("admin.bot_roles.forever_warning.admin"),
        "forever grants show a warning"
      );
  });
});
