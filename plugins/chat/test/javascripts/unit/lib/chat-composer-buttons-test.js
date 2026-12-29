import { module, test } from "qunit";
import { i18n } from "discourse-i18n";
import {
  chatComposerButtons,
  chatComposerButtonsDependentKeys,
  clearChatComposerButtons,
  registerChatComposerButton,
} from "discourse/plugins/chat/discourse/lib/chat-composer-buttons";

module("Unit | chat-composer-buttons", function (hooks) {
  hooks.beforeEach(function () {
    registerChatComposerButton({
      id: "foo",
      icon: "xmark",
      dependentKeys: ["test"],
    });

    registerChatComposerButton({
      id: "bar",
      translatedLabel() {
        return this.baz;
      },
    });
  });

  hooks.afterEach(function () {
    clearChatComposerButtons();
  });

  test("chatComposerButtons", function (assert) {
    const button = chatComposerButtons({ baz: "fooz" }, "inline")[1];
    assert.strictEqual(button.id, "bar");
    assert.strictEqual(button.label, "fooz");
  });

  test("the label names a button that has no aria label", function (assert) {
    registerChatComposerButton({ id: "keyed", label: "chat.upload" });
    const [, translated, keyed] = chatComposerButtons(
      { baz: "fooz" },
      "inline"
    );

    assert.strictEqual(translated.ariaLabel, "fooz");
    assert.strictEqual(keyed.ariaLabel, i18n("chat.upload"));
    assert.strictEqual(keyed.label, "chat.upload");
    assert.strictEqual(translated.translatedLabel, "fooz");
    assert.strictEqual(keyed.translatedLabel, i18n("chat.upload"));
  });

  test("chatComposerButtonsDependentKeys", function (assert) {
    assert.deepEqual(chatComposerButtonsDependentKeys(), ["test"]);
  });
});
