import { render, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { USER_OPTION_COMPOSITION_MODES } from "discourse/lib/constants";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import ChatComposerPendingThread from "discourse/plugins/chat/discourse/components/chat/composer/pending-thread";
import ChatFabricators from "discourse/plugins/chat/discourse/lib/fabricators";
import ChatMessage from "discourse/plugins/chat/discourse/models/chat-message";

module("Component | ChatComposer | rich editor Escape", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.siteSettings.enable_composer_picker_and_rich_chat = true;
    this.currentUser.set(
      "user_option.composition_mode",
      USER_OPTION_COMPOSITION_MODES.rich
    );
    this.channel = new ChatFabricators(this.owner).channel();
    this.draft = ChatMessage.createDraftMessage(this.channel, {
      user: this.currentUser,
      message: "draft",
    });
    this.pane = { sending: false };
    this.site.hashtag_configurations = { "chat-composer": [] };
  });

  async function pressEscape(options) {
    await render(
      <template>
        <ChatComposerPendingThread
          @channel={{this.channel}}
          @draft={{this.draft}}
          @pane={{this.pane}}
        />
      </template>
    );
    await waitFor(".chat-composer__input.ProseMirror");

    const event = new KeyboardEvent("keydown", {
      key: "Escape",
      bubbles: true,
      cancelable: true,
      ...options,
    });
    const handled = sinon.spy(event, "stopPropagation");
    document
      .querySelector(".chat-composer__input.ProseMirror")
      .dispatchEvent(event);
    return handled;
  }

  test("Escape is handled by the composer", async function (assert) {
    const handled = await pressEscape.call(this);

    assert.true(handled.called);
  });

  test("Escape is left alone while an IME composition is active", async function (assert) {
    const handled = await pressEscape.call(this, { isComposing: true });

    assert.false(handled.called);
  });
});
