import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import ChatMentionWarnings from "discourse/plugins/chat/discourse/components/chat-mention-warnings";

module("Component | ChatMentionWarnings", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.tracker = this.owner.lookup("service:chat-composer-warnings-tracker");
  });

  // parity: plugin-chat.mention-limit-links
  test("links admins to the mention limit settings", async function (assert) {
    this.currentUser.admin = true;
    this.tracker.tooManyMentions = true;

    await render(<template><ChatMentionWarnings /></template>);

    assert
      .dom(".chat-mention-warnings a")
      .hasAttribute(
        "href",
        "/admin/site_settings/category/plugins?filter=max_mentions_per_chat_message"
      );

    this.tracker.tooManyMentions = false;
    this.tracker.overMembersLimitGroupMentions = ["designers"];

    await render(<template><ChatMentionWarnings /></template>);

    assert
      .dom(".chat-mention-warnings a")
      .hasAttribute(
        "href",
        "/admin/site_settings/category/plugins?filter=max_users_notified_per_group_mention"
      );
  });

  // parity: plugin-chat.mention-limit-links.non-admin
  test("does not link non-admins to settings", async function (assert) {
    this.currentUser.admin = false;
    this.tracker.tooManyMentions = true;

    await render(<template><ChatMentionWarnings /></template>);

    assert.dom(".chat-mention-warnings").exists();
    assert.dom(".chat-mention-warnings a").doesNotExist();
  });
});
