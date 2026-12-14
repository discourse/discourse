import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import ChatComposerDropdown from "discourse/plugins/chat/discourse/components/chat-composer-dropdown";

module("Component | ChatComposerDropdown", function (hooks) {
  setupRenderingTest(hooks);

  test("buttons", async function (assert) {
    this.buttons = [{ id: "foo", icon: "xmark", action: () => {} }];

    await render(
      <template><ChatComposerDropdown @buttons={{this.buttons}} /></template>
    );
    await click(".chat-composer-dropdown__trigger-btn");

    assert.dom(".chat-composer-dropdown__item.foo").exists();
    assert
      .dom(".chat-composer-dropdown__action-btn.foo .d-icon-xmark")
      .exists();
  });

  test("shows a label that is already translated", async function (assert) {
    this.buttons = [
      { id: "plain", translatedLabel: "Plain text", action: () => {} },
      {
        id: "switch",
        translatedLabel: "Switch text",
        toggled: true,
        action: () => {},
      },
    ];

    await render(
      <template><ChatComposerDropdown @buttons={{this.buttons}} /></template>
    );
    await click(".chat-composer-dropdown__trigger-btn");

    assert
      .dom(".chat-composer-dropdown__action-btn.plain")
      .hasText("Plain text");
    assert
      .dom(
        ".chat-composer-dropdown__item.switch .chat-composer-dropdown__toggle-label"
      )
      .hasText("Switch text");
    assert
      .dom(".chat-composer-dropdown__item.switch .d-toggle-switch__checkbox")
      .hasAria("label", "Switch text");
  });
});
