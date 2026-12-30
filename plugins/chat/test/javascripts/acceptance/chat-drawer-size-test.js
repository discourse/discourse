import { getOwner } from "@ember/owner";
import { click, find, settled, visit, waitFor } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

acceptance("Chat | Drawer size", function (needs) {
  needs.user({ has_chat_enabled: true });
  needs.settings({ chat_enabled: true, enable_public_channels: true });

  needs.pretender((server, helper) => {
    server.get("/chat/api/me/channels", () =>
      helper.response({
        direct_message_channels: [],
        public_channels: [],
        meta: { message_bus_last_ids: {} },
        tracking: {},
      })
    );
  });

  test("reopens at the last size after closing with the close button", async function (assert) {
    await visit("/latest");

    const owner = getOwner(this);
    const chatDrawerSize = owner.lookup("service:chat-drawer-size");
    const openDrawer = async () => {
      owner
        .lookup("service:app-events")
        .trigger("chat:open-url", "/chat/channels");
      await waitFor(".chat-drawer.is-expanded .c-navbar__close-drawer-button");
      await settled();
    };

    await openDrawer();
    assert.notStrictEqual(find(".chat-drawer").style.width, "510px");
    assert.notStrictEqual(find(".chat-drawer").style.height, "610px");

    // what the drawer stores when its corner is dragged
    chatDrawerSize.size = { width: 510, height: 610 };

    await click(".c-navbar__close-drawer-button");
    assert.dom(".chat-drawer").doesNotExist();

    await openDrawer();
    assert.strictEqual(find(".chat-drawer").style.width, "510px");
    assert.strictEqual(find(".chat-drawer").style.height, "610px");
  });
});
