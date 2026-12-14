import { render, triggerEvent, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import DMenus from "discourse/float-kit/components/d-menus";
import { USER_OPTION_COMPOSITION_MODES } from "discourse/lib/constants";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import ChatComposerChannel from "discourse/plugins/chat/discourse/components/chat/composer/channel";
import ChatFabricators from "discourse/plugins/chat/discourse/lib/fabricators";

module(
  "Integration | Component | ChatComposer | hashtag autocomplete",
  function (hooks) {
    setupRenderingTest(hooks);

    test("suggests hashtags only outside links", async function (assert) {
      this.siteSettings.chat_enabled = true;
      this.siteSettings.enable_composer_picker_and_rich_chat = true;
      this.currentUser.set(
        "user_option.composition_mode",
        USER_OPTION_COMPOSITION_MODES.rich
      );
      this.site.hashtag_configurations = { "chat-composer": ["category"] };
      this.channel = new ChatFabricators(this.owner).channel();
      this.channel.resetDraft(this.currentUser);
      this.channel.draft.message =
        "[docs #giz here](https://example.com) and read #giz more";

      const category = {
        id: 123,
        text: "Gizmos",
        ref: "gizmos",
        relative_url: "/c/gizmos/123",
        type: "category",
        style_type: "square",
        colors: ["0088CC"],
      };
      pretender.get("/hashtags", () => response({ category: [] }));
      pretender.get("/hashtags/search.json", ({ queryParams }) =>
        response({ results: queryParams.term === "giz" ? [category] : [] })
      );

      await render(
        <template>
          <ChatComposerChannel @channel={{this.channel}} />
          <DMenus />
        </template>
      );

      const input = await waitFor(".chat-composer__input.ProseMirror");
      const editor = this.owner.lookup("service:chat-channel-composer").editor;

      assert.dom(".chat-composer__input a").hasText("docs #giz here");
      editor.selectText(1 + "docs #giz".length, 0);
      await triggerEvent(input, "keyup", { key: "z" });
      assert.dom(".hashtag-autocomplete").doesNotExist();

      editor.selectText(1 + "docs #giz here and read #giz".length, 0);
      await triggerEvent(input, "keyup", { key: "z" });
      assert.dom(".hashtag-autocomplete__link").hasText(category.text);
    });
  }
);
