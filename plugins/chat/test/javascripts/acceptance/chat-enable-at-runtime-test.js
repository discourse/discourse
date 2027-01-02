import { getOwner } from "@ember/owner";
import { settled, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

acceptance("Chat | Enable at runtime", function (needs) {
  needs.user({ can_chat: true, has_chat_enabled: false });
  needs.settings({ chat_enabled: true });

  needs.pretender((server, helper) => {
    server.get("/chat/api/me/channels", () =>
      helper.response({
        direct_message_channels: [],
        public_channels: [],
        meta: { message_bus_last_ids: {} },
      })
    );
  });

  test("sets up embedded chat without the full chat UI", async function (assert) {
    await visit("/");

    assert.dom(document.body).doesNotHaveClass("chat-enabled");

    const chat = getOwner(this).lookup("service:chat");
    await chat.enableChat();
    await settled();

    assert.true(chat.userCanChat, "user can chat");
    assert.dom(document.body).hasClass("chat-enabled");
    assert
      .dom(".chat-header-icon")
      .doesNotExist("waits for the next page load to offer the full chat UI");

    getOwner(this).lookup("service:app-events").trigger("chat:enabled");
    await settled();

    assert
      .dom(document.body)
      .hasClass("chat-enabled", "repeated chat:enabled events are harmless");
  });
});
