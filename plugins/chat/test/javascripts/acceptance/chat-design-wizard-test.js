import { getOwner } from "@ember/owner";
import { currentURL, settled, visit, waitFor } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const CHAT_HOMEPAGE = "/chat/c/general/11";

acceptance("Chat | Design wizard", function (needs) {
  needs.user({ admin: true, has_chat_enabled: true });
  needs.settings({ chat_enabled: true, enable_public_channels: true });

  needs.pretender((server, helper) => {
    server.get("/admin/config/design-wizard.json", () =>
      helper.response({
        themes: [],
        base_font: "inter",
        heading_font: "inter",
        homepage: "latest",
        additional_homepages: [{ id: "chat", path: CHAT_HOMEPAGE }],
      })
    );

    server.get("/chat/api/me/channels", () =>
      helper.response({
        direct_message_channels: [],
        public_channels: [
          { id: 11, title: "General" },
          { id: 12, title: "Support" },
        ].map((channel) => ({
          ...channel,
          chatable_type: "Category",
          chatable: { color: "ff0000" },
          meta: { message_bus_last_ids: {} },
          current_user_membership: { following: true },
        })),
        meta: { message_bus_last_ids: {} },
        tracking: {},
      })
    );

    server.get("/chat/api/channels/:channelId/messages", () =>
      helper.response({ messages: [], meta: {} })
    );
    server.post("/chat/api/channels/:channelId/drafts", () =>
      helper.response({})
    );
  });

  test("previews the chat homepage full page while preserving the drawer preference", async function (assert) {
    await visit("/latest");

    const owner = getOwner(this);
    const designWizard = owner.lookup("service:design-wizard");
    const chatStateManager = owner.lookup("service:chat-state-manager");
    const router = owner.lookup("service:router");
    chatStateManager.prefersDrawer();
    owner
      .lookup("service:app-events")
      .trigger("chat:open-url", "/chat/channels");
    await waitFor(".chat-drawer.is-expanded .public-channels");
    await settled();

    try {
      await designWizard.start();
      designWizard.selectHomepage("chat");
      await settled();

      assert.strictEqual(
        currentURL(),
        CHAT_HOMEPAGE,
        "the preview navigates to full page chat"
      );
      assert.dom(".chat-drawer").doesNotExist("the existing drawer closes");
    } finally {
      if (designWizard.active) {
        designWizard.stop();
      }
    }

    await visit("/latest");
    await assert.rejects(
      router.transitionTo("/chat/c/support/12"),
      /TransitionAborted/,
      "normal navigation redirects to the drawer"
    );

    await waitFor(
      ".chat-drawer.is-expanded .chat-channel.--loaded[data-id='12']"
    );
    await settled();
    assert.strictEqual(currentURL(), "/latest", "the topic list stays open");
  });
});
