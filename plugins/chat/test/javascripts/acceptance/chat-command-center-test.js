import { getOwner } from "@ember/owner";
import {
  click,
  currentURL,
  fillIn,
  find,
  findAll,
  settled,
  triggerKeyEvent,
  visit,
} from "@ember/test-helpers";
import { test } from "qunit";
import searchFixtures from "discourse/tests/fixtures/search-fixtures";
import {
  acceptance,
  metaModifier,
} from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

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

  test("does not open Command Center or query chatables for anonymous users", async function (assert) {
    chatablesCalled = false;
    await visit("/latest");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    assert
      .dom(".command-center-modal")
      .doesNotExist("does not open Command Center modal when anonymous");
    assert.false(
      chatablesCalled,
      "does not request /chat/api/chatables when anonymous"
    );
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

acceptance("Chat | Command center prioritization", function (needs) {
  needs.user({ has_chat_enabled: true });
  needs.settings({ chat_enabled: true, enable_command_center: true });

  needs.pretender((server, helper) => {
    server.get("/u/search/users", () =>
      helper.response({ users: [], groups: [] })
    );

    server.get("/search/query", () =>
      helper.response({
        posts: [],
        topics: [],
        users: [],
        categories: [],
        tags: [],
      })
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
            title: "Dev Chat",
            slug: "dev-chat",
            chatable_type: "Category",
            chatable_id: 7,
            meta: { message_bus_last_ids: {} },
            current_user_membership: { following: true },
            chatable: { id: 7, color: "000", name: "dev" },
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

    server.get("/chat/api/channels/11/messages", () =>
      helper.response({ messages: [], meta: { can_delete_self: true } })
    );

    server.post("/chat/api/channels/11/drafts", () => helper.response({}));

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
              title: "Support Chat",
              slug: "support-chat",
              chatable_type: "Category",
              chatable_id: 6,
              chatable: { id: 6, color: "b99", name: "support" },
            },
          },
        ],
      })
    );
  });

  test("does not prioritize chat channels outside chat routes when drawer is closed", async function (assert) {
    await visit("/latest");
    await getOwner(this).lookup("service:chat").loadChannels();
    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    assert.notStrictEqual(
      find("[data-group]")?.dataset.group,
      "chat",
      "does not place Chat group first on empty query outside chat"
    );

    await fillIn(".command-center__input", "dev");

    const groups = findAll("[data-group]").map((el) => el.dataset.group);
    assert.true(groups.includes("categories"), "renders Categories group");
    assert.true(groups.includes("chat"), "renders Chat group");
    assert.true(
      groups.indexOf("categories") < groups.indexOf("chat"),
      "keeps Categories group ahead of Chat group outside chat"
    );
  });

  test("prioritizes chat channels in full-page chat on empty and matching queries", async function (assert) {
    await visit("/chat/c/dev-chat/11");

    const chatStateManager = getOwner(this).lookup(
      "service:chat-state-manager"
    );
    assert.true(
      chatStateManager.isFullPageActive,
      "activates full-page chat state on chat route"
    );

    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    assert.strictEqual(
      find("[data-group]")?.dataset.group,
      "chat",
      "places Chat group first on empty query in full-page chat"
    );
    assert.true(
      find(
        '[data-group="chat"] .command-center__item'
      )?.dataset.commandId?.startsWith("chat:channel:"),
      "places chat channels ahead of chat actions in full-page chat"
    );

    await fillIn(".command-center__input", "dev");

    const devGroups = findAll("[data-group]").map((el) => el.dataset.group);
    assert.strictEqual(
      devGroups[0],
      "chat",
      "places Chat group first for matching query in full-page chat"
    );
    assert.true(
      devGroups.includes("categories"),
      "renders matching Categories group"
    );
    assert.true(
      devGroups.indexOf("chat") < devGroups.indexOf("categories"),
      "places Chat group ahead of Categories group for matching query"
    );
    assert
      .dom('[data-group="chat"] [data-command-id="chat:channel:11"]')
      .exists("surfaces matching channel in prioritized Chat group");

    await fillIn(".command-center__input", "support");

    const supportGroups = findAll("[data-group]").map((el) => el.dataset.group);
    assert.true(
      supportGroups.includes("categories"),
      "renders matching Categories group for support query"
    );
    assert.true(
      supportGroups.indexOf("chat") < supportGroups.indexOf("categories"),
      "places async searchable chat channel ahead of Categories group"
    );
    assert
      .dom('[data-group="chat"] [data-command-id="chat:channel:22"]')
      .exists("surfaces matching async channel in prioritized Chat group");
  });

  test("prioritizes chat channels only when the chat drawer is expanded", async function (assert) {
    await visit("/latest");
    await getOwner(this).lookup("service:chat").loadChannels();

    const chatStateManager = getOwner(this).lookup(
      "service:chat-state-manager"
    );
    const commandCenter = getOwner(this).lookup("service:command-center");

    chatStateManager.isDrawerActive = true;
    chatStateManager.isDrawerExpanded = true;
    await settled();

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    assert.strictEqual(
      find("[data-group]")?.dataset.group,
      "chat",
      "places Chat group first on empty query when chat drawer is expanded"
    );

    await fillIn(".command-center__input", "dev");
    const expandedGroups = findAll("[data-group]").map(
      (el) => el.dataset.group
    );
    assert.true(
      expandedGroups.includes("chat"),
      "renders matching Chat group when chat drawer is expanded"
    );
    assert.true(
      expandedGroups.includes("categories"),
      "renders matching Categories group when chat drawer is expanded"
    );
    assert.true(
      expandedGroups.indexOf("chat") < expandedGroups.indexOf("categories"),
      "places Chat group ahead of Categories when chat drawer is expanded"
    );

    await commandCenter.close();

    chatStateManager.isDrawerExpanded = false;
    await settled();

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    assert.notStrictEqual(
      find("[data-group]")?.dataset.group,
      "chat",
      "does not place Chat group first when chat drawer is collapsed"
    );

    await fillIn(".command-center__input", "dev");
    const collapsedGroups = findAll("[data-group]").map(
      (el) => el.dataset.group
    );
    assert.true(
      collapsedGroups.includes("chat"),
      "renders matching Chat group when chat drawer is collapsed"
    );
    assert.true(
      collapsedGroups.includes("categories"),
      "renders matching Categories group when chat drawer is collapsed"
    );
    assert.true(
      collapsedGroups.indexOf("chat") > collapsedGroups.indexOf("categories"),
      "keeps Categories ahead of Chat when chat drawer is collapsed"
    );
  });
});

acceptance("Chat | Command center prefixes", function (needs) {
  needs.user({ has_chat_enabled: true });
  needs.settings({
    chat_enabled: true,
    enable_command_center: true,
    enable_emoji: true,
  });

  needs.pretender((server, helper) => {
    server.get("/u/search/users", () =>
      helper.response({ users: [], groups: [] })
    );

    server.get("/search/query", () =>
      helper.response({
        posts: [],
        topics: [],
        users: [],
        categories: [],
        tags: [],
      })
    );

    server.get("/chat/api/chatables", () =>
      helper.response({
        users: [],
        groups: [],
        direct_message_channels: [],
        category_channels: [],
      })
    );

    server.get("/chat/api/me/channels", () =>
      helper.response({
        direct_message_channels: [
          {
            id: 75,
            title: "@alice",
            chatable_type: "DirectMessage",
            chatable_id: 2,
            last_message: { id: 101, created_at: "2026-01-01T00:00:00Z" },
            meta: { message_bus_last_ids: {} },
            current_user_membership: { following: true },
            chatable: {
              users: [
                {
                  id: 2,
                  username: "alice",
                  name: "Alice Example",
                  avatar_template:
                    "/letter_avatar_proxy/v4/letter/a/8c91f0/{size}.png",
                },
              ],
              group: false,
            },
          },
          {
            id: 76,
            title: "Team Room",
            chatable_type: "DirectMessage",
            chatable_id: 3,
            memberships_count: 3,
            last_message: { id: 102, created_at: "2026-01-02T00:00:00Z" },
            meta: { message_bus_last_ids: {} },
            current_user_membership: { following: true },
            chatable: {
              users: [
                {
                  id: 2,
                  username: "alice",
                  name: "Alice Example",
                  avatar_template:
                    "/letter_avatar_proxy/v4/letter/a/8c91f0/{size}.png",
                },
                {
                  id: 3,
                  username: "bob",
                  name: "Bob Example",
                  avatar_template:
                    "/letter_avatar_proxy/v4/letter/b/8c91f0/{size}.png",
                },
              ],
              group: true,
            },
          },
        ],
        public_channels: [
          {
            id: 11,
            title: "Secret Channel",
            slug: "secret-channel",
            chatable_type: "Category",
            chatable_id: 1,
            meta: { message_bus_last_ids: {} },
            current_user_membership: { following: true },
            chatable: {
              id: 1,
              color: "0088CC",
              name: "General",
              read_restricted: true,
            },
          },
          {
            id: 12,
            title: "Party Channel",
            slug: "party-channel",
            emoji: "tada",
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
            12: { unread_count: 0, mention_count: 0 },
            75: { unread_count: 0, mention_count: 0 },
            76: { unread_count: 0, mention_count: 0 },
          },
          thread_tracking: {},
        },
      })
    );
  });

  test("renders sidebar-matching icons, colors, badges, avatars, emojis, and counts for chat items", async function (assert) {
    await visit("/latest");
    await getOwner(this).lookup("service:chat").loadChannels();
    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    await fillIn(".command-center__input", "secret");
    assert
      .dom('[data-command-id="chat:channel:11"] .d-icon-d-chat')
      .exists("renders d-chat icon for public category channel");
    assert
      .dom(
        '[data-command-id="chat:channel:11"] .command-center__item-badge.d-icon-lock'
      )
      .exists("renders lock badge for restricted category channel");
    assert.strictEqual(
      getComputedStyle(
        find('[data-command-id="chat:channel:11"] .command-center__item-icon')
      ).color,
      "rgb(0, 136, 204)",
      "applies category color to public channel icon"
    );

    await fillIn(".command-center__input", "party");
    assert
      .dom(
        '[data-command-id="chat:channel:12"] .command-center__item-emoji .emoji[title="tada"]'
      )
      .exists("renders channel emoji when present and emoji is enabled");

    await fillIn(".command-center__input", "alice");
    assert
      .dom('[data-command-id="chat:channel:75"] img.command-center__item-image')
      .exists("renders user avatar image for 1:1 DM channel");

    await fillIn(".command-center__input", "team room");
    assert
      .dom('[data-command-id="chat:channel:76"] .command-center__item-text')
      .hasText("3", "renders member count badge for group DM channel");

    await fillIn(".command-center__input", "toggle chat");
    assert
      .dom('[data-command-id="chat:toggle-drawer"] .d-icon-d-chat')
      .exists("renders d-chat icon for toggle drawer action");
  });
});

acceptance("Chat | Command center entity quick actions", function (needs) {
  needs.user({ has_chat_enabled: true });
  needs.settings({ chat_enabled: true, enable_command_center: true });

  let dmPayload = null;

  needs.pretender((server, helper) => {
    server.get("/u/search/users", () =>
      helper.response({
        users: [
          {
            id: 42,
            username: "alice",
            name: "Alice Example",
            avatar_template:
              "/letter_avatar_proxy/v4/letter/a/8c91f0/{size}.png",
          },
          {
            id: 43,
            username: "bob",
            name: "Bob Disabled",
            avatar_template:
              "/letter_avatar_proxy/v4/letter/b/8c91f0/{size}.png",
          },
        ],
        groups: [
          {
            id: 10,
            name: "designers",
            full_name: "Designers",
            messageable: true,
          },
          {
            id: 11,
            name: "silent-team",
            full_name: "Silent Team",
            messageable: true,
          },
          {
            id: 12,
            name: "huge-team",
            full_name: "Huge Team",
            messageable: true,
          },
        ],
      })
    );

    server.get("/search/query", () =>
      helper.response(searchFixtures["search/query"])
    );

    server.get("/chat/api/me/channels", () =>
      helper.response({
        direct_message_channels: [],
        public_channels: [],
        meta: { message_bus_last_ids: {} },
        tracking: { channel_tracking: {}, thread_tracking: {} },
      })
    );

    server.get("/chat/api/chatables", (request) => {
      const term = (request.queryParams.term || "").toLowerCase();
      const includeUsers = request.queryParams.include_users === "true";
      const includeGroups = request.queryParams.include_groups === "true";

      const allUsers = [
        {
          identifier: "u-42",
          type: "user",
          model: {
            id: 42,
            username: "alice",
            name: "Alice Example",
            can_chat: true,
            has_chat_enabled: true,
          },
        },
        {
          identifier: "u-43",
          type: "user",
          model: {
            id: 43,
            username: "bob",
            name: "Bob Disabled",
            can_chat: true,
            has_chat_enabled: false,
          },
        },
      ];

      const allGroups = [
        {
          identifier: "g-10",
          type: "group",
          model: {
            id: 10,
            name: "designers",
            full_name: "Designers",
            chat_enabled: true,
            chat_enabled_user_count: 2,
            can_chat: true,
          },
        },
        {
          identifier: "g-11",
          type: "group",
          model: {
            id: 11,
            name: "silent-team",
            full_name: "Silent Team",
            chat_enabled: true,
            chat_enabled_user_count: 0,
            can_chat: true,
          },
        },
        {
          identifier: "g-12",
          type: "group",
          model: {
            id: 12,
            name: "huge-team",
            full_name: "Huge Team",
            chat_enabled: true,
            chat_enabled_user_count: 100,
            can_chat: false,
          },
        },
      ];

      return helper.response({
        users: includeUsers
          ? allUsers.filter((entry) =>
              entry.model.username.toLowerCase().includes(term)
            )
          : [],
        groups: includeGroups
          ? allGroups.filter((entry) =>
              entry.model.name.toLowerCase().includes(term)
            )
          : [],
        direct_message_channels: [],
        category_channels: [],
      });
    });

    server.post("/chat/api/direct-message-channels.json", (request) => {
      dmPayload = request.requestBody;
      return helper.response({
        channel: {
          id: 99,
          title: "@alice",
          slug: "alice",
          chatable_id: 99,
          chatable_type: "DirectMessage",
          meta: { message_bus_last_ids: {} },
          current_user_membership: { following: true },
          last_message: { id: 1, created_at: "2026-12-01T00:00:00Z" },
          chatable: {
            users: [{ id: 42, username: "alice", name: "Alice Example" }],
            group: false,
          },
        },
      });
    });

    server.get("/chat/api/channels/99", () =>
      helper.response({
        channel: {
          id: 99,
          title: "@alice",
          slug: "alice",
          chatable_id: 99,
          chatable_type: "DirectMessage",
          meta: { message_bus_last_ids: {} },
          current_user_membership: { following: true },
          last_message: { id: 1, created_at: "2026-12-01T00:00:00Z" },
          chatable: {
            users: [{ id: 42, username: "alice", name: "Alice Example" }],
            group: false,
          },
        },
      })
    );

    server.get("/chat/api/channels/99/messages", () =>
      helper.response({ messages: [], meta: {} })
    );

    server.post("/chat/api/channels/99/drafts", () => helper.response({}));
  });

  test("adds Chat DM quick action to user and group sub-menus", async function (assert) {
    dmPayload = null;
    await visit("/latest");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    await fillIn(".command-center__input", "designers");
    await click('[data-command-id="group:designers"]');

    assert.deepEqual(
      findAll('[data-group="actions"] .command-center__item')
        .slice(0, 2)
        .map((element) => element.dataset.commandId),
      ["group:view:designers", "chat:dm:group:designers"],
      "places Chat with Designers right after Go to group"
    );

    await click('[data-command-id="chat:dm:group:designers"]');
    assert.true(
      decodeURIComponent(dmPayload).includes("target_groups[]=designers"),
      "creates group DM channel when selecting Chat DM action"
    );

    dmPayload = null;
    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    await fillIn(".command-center__input", "alice");
    await click('[data-command-id="user:alice"]');

    assert.deepEqual(
      findAll('[data-group="actions"] .command-center__item')
        .slice(0, 2)
        .map((element) => element.dataset.commandId),
      ["user:profile:alice", "chat:dm:user:alice"],
      "places Chat with @alice right after Go to profile"
    );

    await click('[data-command-id="chat:dm:user:alice"]');
    assert.true(
      decodeURIComponent(dmPayload).includes("target_usernames[]=alice"),
      "creates user DM channel when selecting Chat DM action"
    );
  });

  test("does not create a self-DM when selecting Chat with a disabled user or ineligible group", async function (assert) {
    dmPayload = null;
    await visit("/latest");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    await fillIn(".command-center__input", "bob");
    await click('[data-command-id="user:bob"]');
    await click('[data-command-id="chat:dm:user:bob"]');

    assert.strictEqual(
      dmPayload,
      null,
      "does not call DM creation endpoint when user has chat disabled"
    );
    assert.strictEqual(
      currentURL(),
      "/latest",
      "does not navigate to a self-DM for disabled user"
    );
    assert
      .dom(".dialog-body")
      .hasText(
        i18n("chat.command_center.user_cannot_chat", { username: "bob" }),
        "alerts user that chat is unavailable for disabled recipient"
      );
    await click(".dialog-footer .btn-primary");

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    await fillIn(".command-center__input", "silent-team");
    await click('[data-command-id="group:silent-team"]');
    await click('[data-command-id="chat:dm:group:silent-team"]');

    assert.strictEqual(
      dmPayload,
      null,
      "does not call DM creation endpoint when group has zero chat-enabled users"
    );
    assert.strictEqual(
      currentURL(),
      "/latest",
      "does not navigate to a self-DM for group with zero chat-enabled users"
    );
    assert.dom(".dialog-body").hasText(
      i18n("chat.command_center.group_cannot_chat", {
        group: "Silent Team",
      }),
      "alerts user that chat is unavailable for group with no enabled users"
    );
    await click(".dialog-footer .btn-primary");

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    await fillIn(".command-center__input", "huge-team");
    await click('[data-command-id="group:huge-team"]');
    await click('[data-command-id="chat:dm:group:huge-team"]');

    assert.strictEqual(
      dmPayload,
      null,
      "does not call DM creation endpoint when group exceeds chat limit"
    );
    assert.strictEqual(
      currentURL(),
      "/latest",
      "does not navigate to a self-DM for ineligible group"
    );
    assert
      .dom(".dialog-body")
      .hasText(
        i18n("chat.command_center.group_cannot_chat", { group: "Huge Team" }),
        "alerts user that chat is unavailable for oversized group"
      );
    await click(".dialog-footer .btn-primary");
  });
});
