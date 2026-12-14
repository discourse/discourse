import { tracked } from "@glimmer/tracking";
import { click, fillIn, render, rerender } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import ChatCreateCategoryChannelButton from "discourse/plugins/chat/discourse/components/chat/create-category-channel-button";
import ChatModalCreateChannel from "discourse/plugins/chat/discourse/components/chat/modal/create-channel";

module("Component | Create category chat channel", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.siteSettings.chat_enabled = true;
    this.siteSettings.max_chat_auto_joined_users = 50;
    this.currentUser.set("has_chat_enabled", true);
  });

  module("button", function () {
    test("renders only with the server capability", async function (assert) {
      const category = tracked({ id: 1, name: "Space" });
      await render(
        <template>
          <ChatCreateCategoryChannelButton @category={{category.value}} />
        </template>
      );
      assert.dom(".create-category-chat-channel").doesNotExist();

      category.value = {
        id: 1,
        name: "Space",
        can_create_chat_channel: true,
      };
      await rerender();
      assert.dom(".create-category-chat-channel").exists();
    });

    test("is hidden when the user cannot use chat", async function (assert) {
      this.currentUser.set("has_chat_enabled", false);
      this.category = { id: 1, name: "Space", can_create_chat_channel: true };
      await render(
        <template>
          <ChatCreateCategoryChannelButton @category={{this.category}} />
        </template>
      );
      assert.dom(".create-category-chat-channel").doesNotExist();
    });
  });

  module("modal with a fixed category", function () {
    test("locks the category and hides staff-only options", async function (assert) {
      pretender.post("/slugs.json", () => response({ slug: "space" }));
      let payload;
      pretender.post("/chat/api/channels", (request) => {
        payload = request.requestBody;
        return response(500, { errors: ["stop"] });
      });

      this.model = { category: { id: 7, name: "Space" } };
      this.closeModal = () => {};
      await render(
        <template>
          <ChatModalCreateChannel
            @closeModal={{this.closeModal}}
            @inline={{true}}
            @model={{this.model}}
          />
        </template>
      );

      assert.dom(".chat-modal-create-channel__fixed-category").hasText("Space");
      assert.dom(".category-chooser").doesNotExist();
      assert.dom("[name='auto_join_users']").doesNotExist();
      assert.dom("[name='threading_enabled']").doesNotExist();
      assert.dom("[name='name']").hasValue("Space");

      await fillIn("[name='name']", "Team");
      await click(".create");

      const sent = new URLSearchParams(payload);
      assert.strictEqual(sent.get("channel[chatable_id]"), "7");
      assert.strictEqual(sent.get("channel[name]"), "Team");
      assert.strictEqual(sent.get("channel[auto_join_users]"), "false");
      assert.strictEqual(sent.get("channel[threading_enabled]"), "false");
    });

    test("without a fixed category keeps the chooser and staff options", async function (assert) {
      this.closeModal = () => {};
      await render(
        <template>
          <ChatModalCreateChannel
            @closeModal={{this.closeModal}}
            @inline={{true}}
          />
        </template>
      );

      assert.dom(".category-chooser").exists();
      assert.dom("[name='auto_join_users']").exists();
      assert.dom("[name='threading_enabled']").exists();
    });
  });
});
