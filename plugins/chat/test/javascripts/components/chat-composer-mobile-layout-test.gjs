import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { forceMobile, resetMobile } from "discourse/lib/mobile";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import ChatComposerPendingThread from "discourse/plugins/chat/discourse/components/chat/composer/pending-thread";
import {
  clearChatComposerButtons,
  registerChatComposerButton,
} from "discourse/plugins/chat/discourse/lib/chat-composer-buttons";
import ChatFabricators from "discourse/plugins/chat/discourse/lib/fabricators";
import ChatMessage from "discourse/plugins/chat/discourse/models/chat-message";

module("Component | ChatComposer | mobile layout", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    forceMobile();
    registerChatComposerButton({
      id: "example",
      icon: "image",
      label: "chat.upload",
      position: "dropdown",
      action() {},
    });
    this.channel = new ChatFabricators(this.owner).channel();
    this.draft = ChatMessage.createDraftMessage(this.channel, {
      user: this.currentUser,
    });
    this.pane = { sending: false };
  });

  hooks.afterEach(function () {
    resetMobile();
    clearChatComposerButtons();
  });

  async function renderComposer() {
    await render(
      <template>
        <ChatComposerPendingThread
          @channel={{this.channel}}
          @draft={{this.draft}}
          @pane={{this.pane}}
        />
      </template>
    );
  }

  test("keeps the buttons beside the input box", async function (assert) {
    await renderComposer.call(this);

    assert.dom(".chat-composer-button.-send").exists({ count: 1 });
    assert.dom(".chat-composer-dropdown__trigger-btn").exists({ count: 1 });
    assert
      .dom(".chat-composer__inner-container .chat-composer-button.-send")
      .doesNotExist();
    assert
      .dom(
        ".chat-composer__inner-container .chat-composer-dropdown__trigger-btn"
      )
      .doesNotExist();
  });

  test("moves the buttons into the input box with the upcoming change", async function (assert) {
    this.siteSettings.enable_composer_picker_and_rich_chat = true;
    await renderComposer.call(this);

    assert
      .dom(".chat-composer__inner-container .chat-composer-button.-send")
      .exists({ count: 1 });
    assert
      .dom(
        ".chat-composer__inner-container .chat-composer-dropdown__trigger-btn"
      )
      .exists({ count: 1 });
  });
});
