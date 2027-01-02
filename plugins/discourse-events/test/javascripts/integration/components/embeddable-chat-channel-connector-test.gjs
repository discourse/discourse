import { getOwner } from "@ember/owner";
import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import EmbeddableChatChannelConnector from "discourse/plugins/discourse-events/discourse/connectors/before-main-outlet/embeddable-chat-channel-connector";

module(
  "Integration | Component | Livestream | embeddable chat channel connector",
  function (hooks) {
    setupRenderingTest(hooks);

    function stubEmbeddableChat(
      context,
      useLivestreamLayout,
      {
        chatDisabledInPreferences = false,
        canRenderChatDisabledPrompt = false,
        isPathAllowed = true,
      } = {}
    ) {
      const owner = getOwner(context);
      owner.unregister("service:embeddable-chat");
      owner.register(
        "service:embeddable-chat",
        {
          useLivestreamLayout,
          chatChannelId: 9,
          chatDisabledInPreferences,
          isPathAllowed,
          canRenderChatChannel: () => false,
          canRenderChatDisabledPrompt: () => canRenderChatDisabledPrompt,
        },
        { instantiate: false }
      );
    }

    test("applies the livestream body class from outside the post stream", async function (assert) {
      stubEmbeddableChat(this, true);

      await render(<template><EmbeddableChatChannelConnector /></template>);

      assert.dom(document.body).hasClass("livestream-topic");
    });

    test("omits the livestream body class when the layout does not apply", async function (assert) {
      stubEmbeddableChat(this, false);

      await render(<template><EmbeddableChatChannelConnector /></template>);

      assert.dom(document.body).doesNotHaveClass("livestream-topic");
    });

    test("renders the disabled-chat prompt and enables chat inline when clicked", async function (assert) {
      const owner = getOwner(this);
      owner.lookup("service:site-settings").chat_enabled = true;

      const enableChat = sinon.fake.resolves();
      owner.unregister("service:chat");
      owner.register("service:chat", { enableChat }, { instantiate: false });

      stubEmbeddableChat(this, true, {
        chatDisabledInPreferences: true,
        canRenderChatDisabledPrompt: true,
      });

      await render(<template><EmbeddableChatChannelConnector /></template>);

      assert
        .dom(document.body)
        .hasClass(
          "livestream-chat-disabled-in-preferences",
          "adds disabled-chat body class"
        );
      assert
        .dom(".livestream-chat-disabled .empty-state__cta button")
        .exists("renders the Enable chat button");

      await click(".livestream-chat-disabled .empty-state__cta button");

      assert.true(enableChat.calledOnce, "calls chat.enableChat() inline");
    });

    test("omits the disabled-chat body class outside the allowed paths", async function (assert) {
      getOwner(this).lookup("service:site-settings").chat_enabled = true;
      stubEmbeddableChat(this, true, {
        chatDisabledInPreferences: true,
        isPathAllowed: false,
      });

      await render(<template><EmbeddableChatChannelConnector /></template>);

      assert
        .dom(document.body)
        .doesNotHaveClass("livestream-chat-disabled-in-preferences");
    });
  }
);
