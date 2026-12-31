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
  waitUntil,
} from "@ember/test-helpers";
import { test } from "qunit";
import searchFixtures from "discourse/tests/fixtures/search-fixtures";
import pretender from "discourse/tests/helpers/create-pretender";
import {
  acceptance,
  metaModifier,
} from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

const EMPTY_SEARCH = {
  posts: [],
  topics: [],
  users: [],
  categories: [],
  tags: [],
};

const EMPTY_CHATABLES = {
  users: [],
  groups: [],
  direct_message_channels: [],
  category_channels: [],
};

function buildPublicChannel(id, title, slug, chatable, extra = {}) {
  return {
    id,
    title,
    slug,
    chatable_type: "Category",
    chatable_id: chatable.id,
    meta: { message_bus_last_ids: {} },
    current_user_membership: { following: true },
    chatable,
    ...extra,
  };
}

function buildDmChannel(id, title, chatable, extra = {}) {
  return {
    id,
    title,
    chatable_type: "DirectMessage",
    chatable_id: chatable.chatable_id ?? 2,
    meta: { message_bus_last_ids: {} },
    current_user_membership: { following: true },
    chatable,
    ...extra,
  };
}

function buildChannelsResponse({
  publicChannels = [],
  directMessageChannels = [],
} = {}) {
  const channelTracking = Object.fromEntries(
    [...publicChannels, ...directMessageChannels].map((channel) => [
      channel.id,
      { unread_count: 0, mention_count: 0 },
    ])
  );

  return {
    direct_message_channels: directMessageChannels,
    public_channels: publicChannels,
    meta: { message_bus_last_ids: {} },
    tracking: {
      channel_tracking: channelTracking,
      thread_tracking: {},
    },
  };
}

acceptance("Chat | Command center", function (needs) {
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
    server.get("/search/query", () => helper.response(EMPTY_SEARCH));

    const devChannel = buildPublicChannel(11, "Dev Chat", "dev-chat", {
      id: 7,
      color: "0088CC",
      name: "dev",
      read_restricted: true,
    });
    const partyChannel = buildPublicChannel(
      12,
      "Party Channel",
      "party-channel",
      { id: 1, color: "0088CC", name: "General" },
      { emoji: "tada" }
    );
    const aliceDm = buildDmChannel(
      75,
      "@alice",
      {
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
      { last_message: { id: 101, created_at: "2026-01-01T00:00:00Z" } }
    );
    const groupDm = buildDmChannel(
      76,
      "Team Room",
      {
        chatable_id: 3,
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
      {
        memberships_count: 3,
        last_message: { id: 102, created_at: "2026-01-02T00:00:00Z" },
      }
    );

    server.get("/chat/api/me/channels", () =>
      helper.response(
        buildChannelsResponse({
          publicChannels: [devChannel, partyChannel],
          directMessageChannels: [aliceDm, groupDm],
        })
      )
    );

    server.get("/chat/api/search", () =>
      helper.response({ messages: [], meta: { has_more: false } })
    );
    server.get("/chat/api/chatables", () =>
      helper.response({
        ...EMPTY_CHATABLES,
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

    server.get("/chat/api/channels/11/messages", () =>
      helper.response({ messages: [], meta: { can_delete_self: true } })
    );
    server.post("/chat/api/channels/11/drafts", () => helper.response({}));
  });

  test("matches joined, DM, and searchable public channels and renders sidebar-matching prefixes", async function (assert) {
    await visit("/latest");
    await getOwner(this).lookup("service:chat").loadChannels();
    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    await fillIn(".command-center__input", "dev");
    assert
      .dom('[data-group="chat"] [data-command-id="chat:channel:11"]')
      .exists("surfaces joined public channel under Chat group");
    assert
      .dom('[data-group="navigation"] a[href="/chat/c/dev-chat/11"]')
      .doesNotExist("does not duplicate chat channel in Navigation group");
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
      .dom('[data-group="chat"] [data-command-id="chat:channel:75"]')
      .exists("matches direct message channel under Chat group");
    assert
      .dom('[data-command-id="chat:channel:75"] img.command-center__item-image')
      .exists("renders user avatar image for 1:1 DM channel");

    await fillIn(".command-center__input", "team room");
    assert
      .dom('[data-command-id="chat:channel:76"] .command-center__item-text')
      .hasText("3", "renders member count badge for group DM channel");

    await fillIn(".command-center__input", "support chat");
    assert
      .dom('[data-group="chat"] [data-command-id="chat:channel:22"]')
      .exists("matches searchable unjoined channel via chatables API");

    await fillIn(".command-center__input", "toggle chat");
    assert
      .dom('[data-command-id="chat:toggle-drawer"] .d-icon-d-chat')
      .exists("renders d-chat icon for toggle drawer action");
  });

  test("prioritizes chat channels only in full-page chat or expanded chat drawer", async function (assert) {
    const groupOrder = () =>
      findAll("[data-group]").map((el) => el.dataset.group);
    const commandCenter = getOwner(this).lookup("service:command-center");
    const chatStateManager = getOwner(this).lookup(
      "service:chat-state-manager"
    );

    await visit("/chat/c/dev-chat/11");
    assert.true(
      chatStateManager.isFullPageActive,
      "activates full-page chat state on chat route"
    );

    assert.dom(".chat-composer__input").exists("renders chat composer input");
    await triggerKeyEvent(
      ".chat-composer__input",
      "keydown",
      "K",
      metaModifier
    );
    assert
      .dom(".command-center-modal")
      .exists("opens Command Center from focused chat composer on mod+K");
    assert.strictEqual(
      find("[data-group]")?.dataset.group,
      "chat",
      "places Chat group first on empty query in full-page chat"
    );
    const emptyChatIds = findAll(
      '[data-group="chat"] .command-center__item'
    ).map((el) => el.dataset.commandId);
    assert.deepEqual(
      emptyChatIds.slice(0, 2),
      ["chat:new-message", "chat:new-group-chat"],
      "places new chat message and new group chat first in full-page chat"
    );
    assert.true(
      emptyChatIds.slice(2).every((id) => id?.startsWith("chat:channel:")),
      "places chat channels ahead of secondary chat actions in full-page chat"
    );

    await fillIn(".command-center__input", "dev");
    const fullPageDevGroups = groupOrder();
    assert.strictEqual(fullPageDevGroups[0], "chat");
    assert.true(
      fullPageDevGroups.indexOf("chat") <
        fullPageDevGroups.indexOf("categories"),
      "places Chat ahead of Categories for matching query in full-page chat"
    );

    // a group that arrives after the order lock renders below locked groups,
    // so load the remote channel first and then refine the query
    await fillIn(".command-center__input", "suppor");
    await fillIn(".command-center__input", "support");
    const fullPageSupportGroups = groupOrder();
    assert.true(
      fullPageSupportGroups.indexOf("chat") <
        fullPageSupportGroups.indexOf("categories"),
      "places async searchable chat channel ahead of Categories in full-page chat"
    );
    assert
      .dom('[data-group="chat"] [data-command-id="chat:channel:22"]')
      .exists("surfaces matching async channel in prioritized Chat group");

    await commandCenter.close();
    await visit("/latest");
    await getOwner(this).lookup("service:chat").loadChannels();

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    assert.notStrictEqual(
      find("[data-group]")?.dataset.group,
      "chat",
      "does not place Chat group first on empty query outside chat"
    );
    assert
      .dom('[data-group="chat"] [data-command-id="chat:new-message"]')
      .exists("shows new chat message by default without a search keyword");
    assert
      .dom('[data-group="chat"] [data-command-id="chat:new-group-chat"]')
      .exists("shows new group chat by default without a search keyword");
    await fillIn(".command-center__input", "dev");
    const closedGroups = groupOrder();
    assert.true(
      closedGroups.indexOf("categories") < closedGroups.indexOf("chat"),
      "keeps Categories ahead of Chat outside chat when drawer is closed"
    );

    await commandCenter.close();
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
    const expandedGroups = groupOrder();
    assert.true(
      expandedGroups.indexOf("chat") < expandedGroups.indexOf("categories"),
      "places Chat ahead of Categories when chat drawer is expanded"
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
    const collapsedGroups = groupOrder();
    assert.true(
      collapsedGroups.indexOf("chat") > collapsedGroups.indexOf("categories"),
      "keeps Categories ahead of Chat when chat drawer is collapsed"
    );
  });

  test("surfaces new chat message and new group chat shortcuts by default without a search keyword", async function (assert) {
    await visit("/latest");
    await getOwner(this).lookup("service:chat").loadChannels();
    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    assert
      .dom('[data-group="chat"] [data-command-id="chat:new-message"]')
      .exists("shows new chat message shortcut without a search keyword")
      .hasText(i18n("chat.command_center.new_message"));
    assert
      .dom('[data-group="chat"] [data-command-id="chat:new-group-chat"]')
      .exists("shows new group chat shortcut without a search keyword")
      .hasText(i18n("chat.command_center.new_group_chat"));
    assert
      .dom('[data-command-id="chat:new-group-chat"] .d-icon-user-group')
      .exists("renders user-group icon for new group chat shortcut");

    await click('[data-command-id="chat:new-group-chat"]');
    await waitUntil(() => find(".chat-modal-new-message"));
    assert
      .dom(".command-center-modal")
      .doesNotExist("closes Command Center before opening group chat modal");
    assert
      .dom(".chat-message-creator__new-group")
      .exists("opens new message modal in new group mode");

    await getOwner(this).lookup("service:modal").close();
    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    await click('[data-command-id="chat:new-message"]');
    await waitUntil(() => find(".chat-modal-new-message"));
    assert
      .dom(".chat-message-creator__search")
      .exists("opens new message modal in search mode");

    await getOwner(this).lookup("service:modal").close();
    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    await fillIn(".command-center__input", "group chat");
    assert
      .dom('[data-group="chat"] [data-command-id="chat:new-group-chat"]')
      .exists("matches new group chat shortcut when searching");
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
      server.get("/chat/api/chatables", () => helper.response(EMPTY_CHATABLES));
      server.get("/chat/api/search", () =>
        helper.response({ messages: [], meta: { has_more: false } })
      );
      server.get("/chat/api/me/channels", () => {
        channelsRequests++;
        if (channelsRequests === 1) {
          return helper.response(500, {});
        }
        return helper.response(
          buildChannelsResponse({
            publicChannels: [
              buildPublicChannel(33, "Recovered Channel", "recovered-channel", {
                id: 1,
                color: "0088CC",
                name: "General",
              }),
            ],
          })
        );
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
      assert
        .dom('[data-group="chat"] [data-command-id="chat:new-group-chat"]')
        .doesNotExist(
          "hides new-group-chat command when public channels and direct messages are both unavailable"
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
      helper.response(buildChannelsResponse())
    );
    server.get("/chat/api/search", () =>
      helper.response({ messages: [], meta: { has_more: false } })
    );

    server.get("/chat/api/chatables", (request) => {
      const term = (request.queryParams.term || "").toLowerCase();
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
        ...EMPTY_CHATABLES,
        users:
          request.queryParams.include_users === "true"
            ? allUsers.filter((entry) =>
                entry.model.username.toLowerCase().includes(term)
              )
            : [],
        groups:
          request.queryParams.include_groups === "true"
            ? allGroups.filter((entry) =>
                entry.model.name.toLowerCase().includes(term)
              )
            : [],
      });
    });

    const dmChannelResponse = {
      channel: buildDmChannel(
        99,
        "@alice",
        {
          users: [{ id: 42, username: "alice", name: "Alice Example" }],
          group: false,
        },
        {
          slug: "alice",
          chatable_id: 99,
          last_message: { id: 1, created_at: "2026-12-01T00:00:00Z" },
        }
      ),
    };

    server.post("/chat/api/direct-message-channels.json", (request) => {
      dmPayload = request.requestBody;
      return helper.response(dmChannelResponse);
    });
    server.get("/chat/api/channels/99", () =>
      helper.response(dmChannelResponse)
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

    for (const [query, entityId, chatActionId, expectedDialogText] of [
      [
        "bob",
        "user:bob",
        "chat:dm:user:bob",
        i18n("chat.command_center.user_cannot_chat", { username: "bob" }),
      ],
      [
        "silent-team",
        "group:silent-team",
        "chat:dm:group:silent-team",
        i18n("chat.command_center.group_cannot_chat", {
          group: "Silent Team",
        }),
      ],
      [
        "huge-team",
        "group:huge-team",
        "chat:dm:group:huge-team",
        i18n("chat.command_center.group_cannot_chat", { group: "Huge Team" }),
      ],
    ]) {
      await triggerKeyEvent(document, "keydown", "K", metaModifier);
      await fillIn(".command-center__input", query);
      await click(`[data-command-id="${entityId}"]`);
      await click(`[data-command-id="${chatActionId}"]`);

      assert.strictEqual(
        dmPayload,
        null,
        `does not call DM endpoint for ${entityId}`
      );
      assert.strictEqual(
        currentURL(),
        "/latest",
        `does not navigate to self-DM for ${entityId}`
      );
      assert.dom(".dialog-body").hasText(expectedDialogText);
      await click(".dialog-footer .btn-primary");
    }
  });
});

acceptance("Chat | Command center recents", function (needs) {
  needs.user({ has_chat_enabled: true });
  needs.settings({
    chat_enabled: true,
    enable_command_center: true,
  });

  needs.pretender((server, helper) => {
    server.get("/u/search/users", () =>
      helper.response({ users: [], groups: [] })
    );
    server.get("/search/query", () => helper.response(EMPTY_SEARCH));
    server.get("/chat/api/chatables", () => helper.response(EMPTY_CHATABLES));
    server.get("/chat/api/search", () =>
      helper.response({ messages: [], meta: { has_more: false } })
    );

    const channels = [
      ...Array.from({ length: 6 }, (_, index) =>
        buildPublicChannel(
          11 + index,
          `Alpha ${index + 1}`,
          `alpha-${index + 1}`,
          { id: 10 + index, color: "0088CC", name: `alpha-${index + 1}` }
        )
      ),
      buildPublicChannel(17, "Zeta Channel", "zeta-7", {
        id: 17,
        color: "0088CC",
        name: "zeta",
      }),
    ];

    server.get("/chat/api/me/channels", () =>
      helper.response(buildChannelsResponse({ publicChannels: channels }))
    );

    server.get("/chat/api/channels/17/messages", () =>
      helper.response({ messages: [], meta: { can_delete_self: true } })
    );
    server.post("/chat/api/channels/17/drafts", () => helper.response({}));
  });

  test("does not duplicate Chat heading when a recent chat channel falls outside the prioritized cap", async function (assert) {
    await visit("/latest");
    await getOwner(this).lookup("service:chat").loadChannels();
    getOwner(this).lookup("service:chat-state-manager").prefersFullPage();

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    await fillIn(".command-center__input", "Zeta");
    await click('[data-command-id="chat:channel:17"]');

    assert.strictEqual(
      currentURL(),
      "/chat/c/zeta-7/17",
      "transitions to selected chat channel"
    );

    await triggerKeyEvent(
      ".chat-composer__input",
      "keydown",
      "K",
      metaModifier
    );

    assert
      .dom('[data-group="chat"] .command-center__group-label')
      .hasText("Chat", "renders Chat heading for prioritized chat channels");
    assert
      .dom('[data-group="recent"] [data-command-id="chat:channel:17"]')
      .exists("surfaces recent channel outside top 6 in Recent group");
    assert
      .dom('[data-group="recent"] .command-center__group-label')
      .hasText("Recent", "renders Recent heading instead of duplicating Chat");
    assert.strictEqual(
      findAll(".command-center__group-label").filter(
        (el) => el.textContent.trim() === "Chat"
      ).length,
      1,
      "renders only one Chat section heading when invoking from chat"
    );
  });
});

acceptance(
  "Chat | Command center badges, global actions, channel context, and message search",
  function (needs) {
    let markAllReadCalled = false;

    needs.user({ has_chat_enabled: true, staff: true });
    needs.settings({
      chat_enabled: true,
      enable_public_channels: true,
      chat_search_enabled: true,
      enable_command_center: true,
      enable_emoji: true,
    });

    needs.pretender((server, helper) => {
      server.get("/u/search/users", () =>
        helper.response({ users: [], groups: [] })
      );
      server.get("/search/query", () => helper.response(EMPTY_SEARCH));

      const devChannel = buildPublicChannel(11, "Dev Chat", "dev-chat", {
        id: 7,
        color: "0088CC",
        name: "dev",
        read_restricted: true,
      });
      devChannel.threading_enabled = true;

      const partyChannel = buildPublicChannel(12, "Party", "party", {
        id: 1,
        color: "0088CC",
        name: "General",
      });

      server.get("/chat/api/me/channels", () => {
        const res = buildChannelsResponse({
          publicChannels: [devChannel, partyChannel],
        });
        res.tracking.channel_tracking[11] = {
          unread_count: 2,
          mention_count: 3,
        };
        res.tracking.channel_tracking[12] = {
          unread_count: 5,
          mention_count: 0,
        };
        return helper.response(res);
      });

      server.get("/chat/api/chatables", () => helper.response(EMPTY_CHATABLES));
      server.get("/chat/api/channels/11", () =>
        helper.response({ channel: devChannel })
      );
      server.get("/chat/api/channels/11/messages", () =>
        helper.response({
          messages: [],
          meta: { can_load_more_past: false, can_load_more_future: false },
        })
      );
      server.post("/chat/api/channels/11/drafts", () => helper.response({}));
      server.put("/chat/api/channels/read", () => {
        markAllReadCalled = true;
        return helper.response({ success: "OK" });
      });
      server.get("/chat/api/search", (request) => {
        const query = request.queryParams.query;
        const channelId = request.queryParams.channel_id;
        return helper.response({
          messages: [
            {
              id: 501,
              message: `Found ${query}`,
              excerpt: `Matched <a class="mention">@alice</a> &amp; &quot;${query}&quot;`,
              chat_channel_id: channelId ? Number(channelId) : 11,
              channel: devChannel,
              user: { id: 2, username: "alice" },
            },
          ],
          meta: {},
        });
      });
    });

    needs.hooks.beforeEach(() => {
      markAllReadCalled = false;
    });

    test("renders channel mention/unread badges, global chat actions, active channel actions, and message search", async function (assert) {
      await visit("/latest");
      await triggerKeyEvent(document, "keydown", "K", metaModifier);

      assert
        .dom(
          '[data-command-id="chat:channel:11"] .command-center__item-badge-count'
        )
        .hasText("3", "shows mention count badge on Dev Chat channel")
        .hasClass("--highlight", "highlights mention badge");
      assert
        .dom(
          '[data-command-id="chat:channel:12"] .command-center__item-badge-count'
        )
        .hasText("5", "shows unread count badge on Party channel")
        .doesNotHaveClass(
          "--highlight",
          "does not highlight unread-only count"
        );

      await fillIn(".command-center__input", ">");
      assert
        .dom('[data-command-id="chat:browse-channels"]')
        .exists("shows Browse chat channels action");
      assert
        .dom('[data-command-id="chat:new-group-chat"]')
        .exists("shows New group chat action in commands scope");
      assert
        .dom('[data-command-id="chat:create-channel"]')
        .exists("shows Create chat channel action for staff");
      assert
        .dom('[data-command-id="chat:next-unread"]')
        .doesNotExist("hides Next unread action outside an active channel");
      assert
        .dom('[data-command-id="chat:prev-unread"]')
        .doesNotExist("hides Previous unread action outside an active channel");
      assert
        .dom('[data-command-id="chat:mark-all-read"]')
        .exists("shows Mark all channels read global chat action");

      await click('[data-command-id="chat:mark-all-read"]');
      await waitUntil(() => markAllReadCalled);
      assert.true(
        markAllReadCalled,
        "executes Mark all channels read API request"
      );

      await triggerKeyEvent(document, "keydown", "K", metaModifier);
      await fillIn(".command-center__input", "deployment");
      await waitUntil(() =>
        find(
          '[data-group="chat_messages"] [data-command-id="chat:message:501"]'
        )
      );
      assert
        .dom('[data-group="chat_messages"] .command-center__group-label')
        .hasText("Chat messages", "groups message matches under Chat messages");
      assert
        .dom(
          '[data-group="chat_messages"] [data-command-id="chat:message:501"]'
        )
        .exists("surfaces slow chat message search results")
        .hasAttribute(
          "href",
          "/chat/c/dev-chat/11/501",
          "links chat search results using chat_channel_id"
        );
      assert
        .dom('[data-command-id="chat:message:501"] .command-center__item-label')
        .hasText(
          'Matched @alice & "deployment"',
          "strips HTML tags and decodes entities in message excerpts"
        );
      assert
        .dom(
          '[data-group="search"] [data-command-id="chat:search-all:deployment"]'
        )
        .exists("groups Search chat fallback under Search");
      assert
        .dom(
          '[data-command-id="chat:search-all:deployment"] mark.command-center__highlight'
        )
        .doesNotExist("does not highlight echoed query in Search chat row");
    });

    test("surfaces active channel contextual actions and channel-scoped search", async function (assert) {
      await visit("/chat/c/dev-chat/11");
      await triggerKeyEvent(document, "keydown", "K", metaModifier);

      assert
        .dom('[data-group="contextual"] [data-command-id="chat:next-unread"]')
        .exists("shows Next unread action inside an active channel");
      assert
        .dom('[data-group="contextual"] [data-command-id="chat:prev-unread"]')
        .exists("shows Previous unread action inside an active channel");
      assert
        .dom(
          '[data-group="contextual"] [data-command-id="chat:channel-threads"]'
        )
        .exists("shows View channel threads when threading is enabled");
      assert
        .dom('[data-group="contextual"] [data-command-id="chat:channel-pins"]')
        .exists("shows View pinned messages contextual action");
      assert
        .dom(
          '[data-group="contextual"] [data-command-id="chat:channel-settings"]'
        )
        .exists("shows Channel settings contextual action");
      assert
        .dom(
          '[data-group="contextual"] [data-command-id="chat:channel-members"]'
        )
        .exists("shows View channel members for category channel");

      await click('[data-command-id="chat:search-in-channel"]');
      await fillIn(".command-center__input", "release");
      await waitUntil(() =>
        find('[data-command-id="chat:channel:11:message:501"]')
      );
      assert
        .dom('[data-command-id="chat:channel:11:message:501"]')
        .exists("renders channel-scoped message results inside submenu");
      assert
        .dom(
          '[data-command-id="chat:channel:11:message:501"] .command-center__item-label'
        )
        .hasText(
          'Matched @alice & "release"',
          "strips HTML tags and decodes entities in channel-scoped excerpts"
        );
    });
  }
);

acceptance("Chat | Command center search priority", function (needs) {
  let searchRequests = [];

  needs.user({ has_chat_enabled: true });
  needs.settings({
    chat_enabled: true,
    enable_public_channels: true,
    chat_search_enabled: true,
    enable_command_center: true,
  });

  needs.hooks.beforeEach(() => {
    searchRequests = [];
  });

  needs.pretender((server, helper) => {
    const deployChannel = buildPublicChannel(
      11,
      "Deployment Updates",
      "deployment-updates",
      { id: 7, color: "0088CC", name: "ops" }
    );

    server.get("/u/search/users", () =>
      helper.response({ users: [], groups: [] })
    );
    server.get("/tags/filter/search", () => helper.response({ results: [] }));
    server.get("/chat/api/chatables", () => helper.response(EMPTY_CHATABLES));
    server.get("/chat/api/me/channels", () =>
      helper.response(
        buildChannelsResponse({ publicChannels: [deployChannel] })
      )
    );
    server.get("/chat/api/search", () =>
      helper.response({
        messages: [
          {
            id: 501,
            message: "deployment checklist ready",
            excerpt: "deployment checklist ready",
            chat_channel_id: 11,
            channel: deployChannel,
            user: { id: 2, username: "alice" },
          },
        ],
        meta: {},
      })
    );
    server.get(
      "/search/query",
      (request) => {
        searchRequests.push(request);
        return helper.response({
          ...EMPTY_SEARCH,
          topics: [
            {
              id: 901,
              title: "Quarterly review notes",
              fancy_title: "Quarterly review notes",
              slug: "quarterly-review-notes",
            },
          ],
        });
      },
      true
    );
  });

  test("orders chat message search results below topics and above search while keeping chat channels above topics", async function (assert) {
    await visit("/latest");
    await getOwner(this).lookup("service:chat").loadChannels();
    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    const fillPromise = fillIn(".command-center__input", "deployment");

    await waitUntil(
      () =>
        find(
          '[data-group="chat_messages"] [data-command-id="chat:message:501"]'
        ) && searchRequests.length > 0
    );

    for (const request of searchRequests.splice(0)) {
      pretender.resolve(request);
    }

    await fillPromise;
    await waitUntil(() =>
      find('[data-group="topics"] [data-command-id="topic:901"]')
    );

    const groupOrder = findAll("[data-group]").map((el) => el.dataset.group);
    assert.true(
      groupOrder.indexOf("chat") < groupOrder.indexOf("topics"),
      "keeps matching chat channel ahead of topics"
    );
    assert.true(
      groupOrder.indexOf("topics") < groupOrder.indexOf("chat_messages"),
      "places body-matched topics ahead of prefix-matched chat messages even when chat search resolves first"
    );
    assert.true(
      groupOrder.indexOf("chat_messages") < groupOrder.indexOf("search"),
      "places chat messages ahead of search fallback"
    );
    assert.strictEqual(
      groupOrder[groupOrder.length - 1],
      "search",
      "keeps search fallback group last"
    );
  });
});

acceptance("Chat | Command center group chat capabilities", function (needs) {
  needs.user({
    has_chat_enabled: true,
    staff: false,
    admin: false,
    moderator: false,
    can_direct_message: true,
  });
  needs.settings({
    chat_enabled: true,
    enable_public_channels: true,
    enable_command_center: true,
    chat_max_direct_message_users: 1,
  });

  needs.pretender((server, helper) => {
    server.get("/u/search/users", () =>
      helper.response({ users: [], groups: [] })
    );
    server.get("/search/query", () => helper.response(EMPTY_SEARCH));
    server.get("/chat/api/chatables", () => helper.response(EMPTY_CHATABLES));
    server.get("/chat/api/search", () =>
      helper.response({ messages: [], meta: { has_more: false } })
    );
    server.get("/chat/api/me/channels", () =>
      helper.response(buildChannelsResponse())
    );
  });

  test("hides new group chat when chat_max_direct_message_users is 1", async function (assert) {
    await visit("/latest");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    assert
      .dom('[data-group="chat"] [data-command-id="chat:new-message"]')
      .exists("shows new chat message shortcut by default");
    assert
      .dom('[data-group="chat"] [data-command-id="chat:new-group-chat"]')
      .doesNotExist(
        "hides new group chat shortcut when only one recipient is allowed"
      );

    await fillIn(".command-center__input", ">");
    assert
      .dom('[data-command-id="chat:new-group-chat"]')
      .doesNotExist("hides new group chat shortcut in commands scope");
  });

  test("hides new group chat when user cannot direct message", async function (assert) {
    getOwner(this).lookup(
      "service:site-settings"
    ).chat_max_direct_message_users = 20;
    getOwner(this)
      .lookup("service:current-user")
      .set("can_direct_message", false);

    await visit("/latest");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    assert
      .dom('[data-group="chat"] [data-command-id="chat:new-message"]')
      .exists(
        "shows new chat message shortcut when public channels are enabled"
      );
    assert
      .dom('[data-group="chat"] [data-command-id="chat:new-group-chat"]')
      .doesNotExist(
        "hides new group chat shortcut when direct messaging is disallowed"
      );

    await fillIn(".command-center__input", ">");
    assert
      .dom('[data-command-id="chat:new-group-chat"]')
      .doesNotExist("hides new group chat shortcut in commands scope");
  });
});
