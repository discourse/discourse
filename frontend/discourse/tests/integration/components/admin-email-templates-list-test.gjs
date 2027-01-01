import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminEmailTemplatesList from "discourse/admin/components/admin-email-templates-list";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

const templates = {
  content: [
    { id: "user_notifications.signup", title: "Signup", can_revert: true },
    {
      id: "user_notifications.account_created",
      title: "Account created",
      can_revert: false,
    },
  ],
};

module("Integration | Component | AdminEmailTemplatesList", function (hooks) {
  setupRenderingTest(hooks);

  test("lists the templates sorted by title", async function (assert) {
    const noop = () => {};

    await render(
      <template>
        <AdminEmailTemplatesList
          @onToggleOverridden={{noop}}
          @showOverriddenOnly={{false}}
          @templates={{templates}}
        />
      </template>
    );

    const rows = [...document.querySelectorAll(".email-templates-list__row")];
    assert.deepEqual(
      rows.map((row) => row.dataset.templateId),
      ["user_notifications.account_created", "user_notifications.signup"]
    );
    assert.dom("#toggle-overridden").isNotChecked();
  });

  test("shows only overridden templates and reports the toggle", async function (assert) {
    const toggle = () => assert.step("toggle");

    await render(
      <template>
        <AdminEmailTemplatesList
          @onToggleOverridden={{toggle}}
          @showOverriddenOnly={{true}}
          @templates={{templates}}
        />
      </template>
    );

    assert.dom(".email-templates-list__row").exists({ count: 1 });
    assert
      .dom(".email-templates-list__row")
      .hasAttribute("data-template-id", "user_notifications.signup");
    assert.dom("#toggle-overridden").isChecked();

    await click("#toggle-overridden");
    assert.verifySteps(["toggle"]);
  });
});
