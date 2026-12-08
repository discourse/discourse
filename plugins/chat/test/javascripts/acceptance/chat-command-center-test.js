import { fillIn, triggerKeyEvent, visit } from "@ember/test-helpers";
import { test } from "qunit";
import searchFixtures from "discourse/tests/fixtures/search-fixtures";
import {
  acceptance,
  metaModifier,
} from "discourse/tests/helpers/qunit-helpers";

acceptance("Chat | Command center", function (needs) {
  needs.user({ has_chat_enabled: true });
  needs.settings({ chat_enabled: true, enable_command_center: true });

  needs.pretender((server, helper) => {
    server.get("/u/search/users", () =>
      helper.response({ users: [], groups: [] })
    );

    server.get("/chat/api/me/channels", () =>
      helper.response({
        direct_message_channels: [
          {
            id: 75,
            title: "@alice",
            chatable_type: "DirectMessage",
            chatable_id: 2,
            meta: { message_bus_last_ids: {} },
            current_user_membership: { following: true },
            chatable: {
              users: [{ id: 2, username: "alice", name: "Alice Example" }],
              group: false,
            },
          },
        ],
        public_channels: [
          {
            id: 11,
            title: "Design Chat",
            slug: "design-chat",
            chatable_type: "Category",
            chatable_id: 1,
            meta: { message_bus_last_ids: {} },
            current_user_membership: { following: true },
            chatable: { id: 1, color: "0088CC", name: "General" },
          },
        ],
        meta: { message_bus_last_ids: {} },
        tracking: {
          channel_tracking: {
            11: { unread_count: 0, mention_count: 0 },
            75: { unread_count: 0, mention_count: 0 },
          },
          thread_tracking: {},
        },
      })
    );

    server.get("/chat/api/chatables", () =>
      helper.response({
        users: [],
        groups: [],
        direct_message_channels: [],
        category_channels: [
          {
            identifier: "c-22",
            type: "channel",
            model: {
              id: 22,
              title: "Watercooler Chat",
              slug: "watercooler-chat",
              chatable_type: "Category",
              chatable_id: 2,
              chatable: { id: 2, color: "AB9364", name: "Lounge" },
            },
          },
        ],
      })
    );
  });

  test("matches joined, DM, and searchable public chat channels in main flow", async function (assert) {
    await visit("/latest");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    await fillIn(".command-center__input", "design");
    assert
      .dom('[data-group="chat"] [data-command-id="chat:channel:11"]')
      .exists("surfaces joined public channel under Chat group");
    assert
      .dom('[data-group="navigation"] a[href="/chat/c/design-chat/11"]')
      .doesNotExist("does not duplicate chat channel in Navigation group");

    await fillIn(".command-center__input", "alice");
    assert
      .dom('[data-group="chat"] [data-command-id="chat:channel:75"]')
      .exists("matches direct message channel under Chat group");

    await fillIn(".command-center__input", "watercooler");
    assert
      .dom('[data-group="chat"] [data-command-id="chat:channel:22"]')
      .exists("matches searchable unjoined channel via chatables API");
  });
});

acceptance("Chat | Command center (anonymous)", function (needs) {
  needs.settings({
    chat_enabled: true,
    enable_public_channels: true,
    chat_allowed_groups: "1|2|4|10",
    enable_command_center: true,
  });

  let chatablesCalled = false;

  needs.pretender((server, helper) => {
    server.get("/u/search/users", () =>
      helper.response({ users: [], groups: [] })
    );

    server.get("/chat/api/me/channels", () =>
      helper.response({
        direct_message_channels: [],
        public_channels: [
          {
            id: 11,
            title: "Public Lounge",
            slug: "public-lounge",
            chatable_type: "Category",
            chatable_id: 1,
            meta: { message_bus_last_ids: {} },
            chatable: { id: 1, color: "0088CC", name: "General" },
          },
        ],
        meta: { message_bus_last_ids: {} },
        tracking: {
          channel_tracking: {
            11: { unread_count: 0, mention_count: 0 },
          },
          thread_tracking: {},
        },
      })
    );

    server.get("/chat/api/chatables", () => {
      chatablesCalled = true;
      return helper.response(403, {});
    });
  });

  test("matches public chat channels for anonymous users without querying chatables", async function (assert) {
    chatablesCalled = false;
    await visit("/latest");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    await fillIn(".command-center__input", "lounge");

    assert.false(
      chatablesCalled,
      "does not request /chat/api/chatables when anonymous"
    );
    assert
      .dom('[data-group="chat"] [data-command-id="chat:channel:11"]')
      .exists("matches public chat channel for anonymous visitor");
    assert
      .dom('[data-group="chat"] [data-command-id="chat:new-message"]')
      .doesNotExist("omits new-message command for anonymous visitor");
  });
});

acceptance(
  "Chat | Command center preload failure and capabilities",
  function (needs) {
    needs.user({
      has_chat_enabled: true,
      staff: false,
      admin: false,
      moderator: false,
      can_direct_message: false,
    });
    needs.settings({
      chat_enabled: true,
      enable_public_channels: false,
      enable_command_center: true,
    });

    let channelsRequests = 0;

    needs.pretender((server, helper) => {
      server.get("/u/search/users", () =>
        helper.response({ users: [], groups: [] })
      );

      server.get("/search/query", () =>
        helper.response(searchFixtures["search/query"])
      );

      server.get("/chat/api/chatables", () =>
        helper.response({
          users: [],
          groups: [],
          direct_message_channels: [],
          category_channels: [],
        })
      );

      server.get("/chat/api/me/channels", () => {
        channelsRequests++;
        if (channelsRequests === 1) {
          return helper.response(500, {});
        }
        return helper.response({
          direct_message_channels: [],
          public_channels: [
            {
              id: 33,
              title: "Recovered Channel",
              slug: "recovered-channel",
              chatable_type: "Category",
              chatable_id: 1,
              meta: { message_bus_last_ids: {} },
              current_user_membership: { following: true },
              chatable: { id: 1, color: "0088CC", name: "General" },
            },
          ],
          meta: { message_bus_last_ids: {} },
          tracking: {
            channel_tracking: { 33: { unread_count: 0, mention_count: 0 } },
            thread_tracking: {},
          },
        });
      });
    });

    test("does not stall core results when channel preload fails and hides new-message when disallowed", async function (assert) {
      channelsRequests = 0;
      await visit("/latest");
      await triggerKeyEvent(document, "keydown", "K", metaModifier);

      assert
        .dom('[data-group="chat"] [data-command-id="chat:new-message"]')
        .doesNotExist(
          "hides new-message command when public channels and direct messages are both unavailable"
        );

      await fillIn(".command-center__input", "vagrant");
      assert
        .dom('[data-group="topics"] .command-center__item')
        .exists(
          "still surfaces core search results even when chat preload fails"
        );

      await fillIn(".command-center__input", "recovered");
      assert
        .dom('[data-group="chat"] [data-command-id="chat:channel:33"]')
        .exists(
          "retries chat channel preload on subsequent search after failure"
        );
    });
  }
);
