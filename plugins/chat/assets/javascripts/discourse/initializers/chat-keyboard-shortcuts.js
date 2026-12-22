import { get } from "@ember/object";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { avatarUrl } from "discourse/lib/avatar-utils";
import getURL from "discourse/lib/get-url";
import { withPluginApi } from "discourse/lib/plugin-api";
import { PLATFORM_KEY_MODIFIER } from "discourse/services/keyboard-shortcuts";
import { i18n } from "discourse-i18n";
import ChatChannel from "discourse/plugins/chat/discourse/models/chat-channel";
import ChatChatable from "discourse/plugins/chat/discourse/models/chat-chatable";

function plainTextFromHtml(html) {
  if (!html) {
    return "";
  }

  const body = new DOMParser().parseFromString(html, "text/html").body;
  for (const img of body.querySelectorAll("img[alt]")) {
    img.replaceWith(img.getAttribute("alt") || "");
  }
  return (body.textContent || "").replace(/\s+/g, " ").trim();
}

async function fetchChatSearchMessages(
  query,
  { channelId, limit = 8, signal } = {}
) {
  let request;
  const onAbort = () => request?.abort?.();
  signal?.addEventListener("abort", onAbort, { once: true });

  try {
    request = ajax("/chat/api/search", {
      data: {
        query,
        limit,
        ...(channelId != null ? { channel_id: channelId } : {}),
      },
    });
    const response = await request;
    if (signal?.aborted || !response) {
      return [];
    }
    return response.messages || [];
  } catch {
    return [];
  } finally {
    signal?.removeEventListener("abort", onAbort);
  }
}

function isUnexpectedSelfDm(channel, currentUser, { allowSelf = false } = {}) {
  if (
    allowSelf ||
    !channel?.isDirectMessageChannel ||
    channel.chatable?.group
  ) {
    return false;
  }

  const currentUsername = currentUser?.username?.toLowerCase();
  const users = channel.chatable?.users || [];
  return (
    Boolean(currentUsername) &&
    users.length === 1 &&
    users[0]?.username?.toLowerCase() === currentUsername
  );
}

async function findChatableTarget(type, identifier) {
  const isUser = type === "user";
  const results = await ajax("/chat/api/chatables", {
    data: {
      term: identifier,
      include_users: isUser,
      include_groups: !isUser,
      include_category_channels: false,
      include_direct_message_channels: false,
    },
  });

  const normalized = identifier.toLowerCase();
  const entries = isUser ? results?.users : results?.groups;
  const match = (entries || []).find((entry) => {
    const candidate = isUser ? entry?.model?.username : entry?.model?.name;
    return candidate?.toLowerCase() === normalized;
  });

  return match ? ChatChatable.create(match) : null;
}

async function openValidatedDm({
  type,
  identifier,
  unavailableMessage,
  targets,
  allowSelf = false,
  isTargetEligible,
  chatService,
  currentUser,
  dialog,
  router,
}) {
  let chatable;
  try {
    chatable = await findChatableTarget(type, identifier);
  } catch (error) {
    popupAjaxError(error);
    return;
  }

  if (!isTargetEligible(chatable)) {
    dialog.alert(unavailableMessage);
    return;
  }

  const channel = await chatService.upsertDmChannel(targets);
  if (!channel) {
    return;
  }

  if (isUnexpectedSelfDm(channel, currentUser, { allowSelf })) {
    dialog.alert(unavailableMessage);
    return;
  }

  router.transitionTo("chat.channel", ...channel.routeModels);
}

function buildChatChannelPrefix(channel, { chatService, siteSettings } = {}) {
  const emoji = siteSettings?.enable_emoji ? channel.emoji : null;

  if (channel.isDirectMessageChannel) {
    if (emoji) {
      return { prefixType: "emoji", prefixValue: emoji };
    }

    const users = channel.chatable?.users || [];
    if (channel.chatable?.group && users.length !== 1) {
      return channel.membershipsCount != null
        ? { prefixType: "text", prefixValue: String(channel.membershipsCount) }
        : {};
    }

    const user = users[0];
    const imageUrl = avatarUrl(user?.avatar_template, "tiny");
    if (!imageUrl) {
      return {};
    }

    const activeUsers = chatService?.presenceChannel?.users;
    const isOnline =
      Boolean(user) &&
      Boolean(
        activeUsers?.find(
          (item) =>
            (user.id != null && get(item, "id") === user.id) ||
            (user.username && get(item, "username") === user.username)
        )
      );

    return {
      prefixType: "image",
      prefixValue: imageUrl,
      ...(isOnline ? { prefixActive: true } : {}),
    };
  }

  const prefixColor = channel.chatable?.color || undefined;
  const prefixBadge = channel.chatable?.read_restricted ? "lock" : undefined;

  return {
    prefixType: emoji ? "emoji" : "icon",
    prefixValue: emoji || "d-chat",
    ...(prefixColor ? { prefixColor } : {}),
    ...(prefixBadge ? { prefixBadge } : {}),
  };
}

function mapChatChannelToItem(
  channel,
  router,
  groupLabel,
  { prioritized = false, chatService, siteSettings } = {}
) {
  const title = channel.displayTitle || channel.unicodeTitle || channel.title;
  if (!title) {
    return null;
  }

  let url;
  try {
    url = router.urlFor("chat.channel", ...channel.routeModels);
  } catch {
    return null;
  }

  const memberKeywords = (channel.chatable?.users || []).flatMap((user) => [
    user.username,
    user.name,
  ]);

  const mentionCount = channel.tracking?.mentionCount ?? 0;
  const unreadCount =
    (channel.tracking?.unreadCount ?? 0) +
    (channel.tracking?.watchedThreadsUnreadCount ?? 0);
  const badgeProps =
    mentionCount > 0
      ? { badgeCount: mentionCount, badgeHighlight: true }
      : unreadCount > 0
        ? { badgeCount: unreadCount }
        : {};

  return {
    id: `chat:channel:${channel.id}`,
    label: title,
    subtitle: channel.isDirectMessageChannel
      ? i18n("chat.command_center.dm_subtitle")
      : channel.description || i18n("chat.command_center.channel_subtitle"),
    icon: "d-chat",
    url,
    group: "chat",
    groupLabel,
    modes: ["default"],
    ...badgeProps,
    ...buildChatChannelPrefix(channel, { chatService, siteSettings }),
    ...(prioritized ? { prioritized: true } : {}),
    keywords: [
      title,
      channel.slug,
      channel.description,
      ...memberKeywords,
      "chat",
      "channel",
    ].filter(Boolean),
  };
}

export default {
  name: "chat-keyboard-shortcuts",

  initialize(container) {
    const chatService = container.lookup("service:chat");
    if (
      !chatService.userCanChat &&
      !chatService.anonymousUserCanViewPublicChat
    ) {
      return;
    }

    const router = container.lookup("service:router");
    const siteSettings = container.lookup("service:site-settings");
    const appEvents = container.lookup("service:app-events");
    const currentUser = container.lookup("service:current-user");
    const dialog = container.lookup("service:dialog");
    const modal = container.lookup("service:modal");
    const chatStateManager = container.lookup("service:chat-state-manager");
    const chatThreadPane = container.lookup("service:chat-thread-pane");
    const chatThreadListPane = container.lookup(
      "service:chat-thread-list-pane"
    );
    const chatChannelsManager = container.lookup(
      "service:chat-channels-manager"
    );

    const openQuickChannelSelector = (e) => {
      if (isInputSelection(e.target) && !isChatComposer(e.target)) {
        return;
      }
      e.preventDefault();
      e.stopPropagation();
      modal.show(
        () =>
          import("discourse/plugins/chat/discourse/components/chat/modal/new-message")
      );
    };

    const handleMoveUpShortcut = (e) => {
      e.preventDefault();
      e.stopPropagation();
      chatService.switchChannelUpOrDown("up");
    };

    const handleMoveDownShortcut = (e) => {
      e.preventDefault();
      e.stopPropagation();
      chatService.switchChannelUpOrDown("down");
    };

    const handleMoveUpUnreadShortcut = (e) => {
      e.preventDefault();
      e.stopPropagation();
      chatService.switchChannelUpOrDown("up", true);
    };

    const handleMoveDownUnreadShortcut = (e) => {
      e.preventDefault();
      e.stopPropagation();
      chatService.switchChannelUpOrDown("down", true);
    };

    const isChatComposer = (el) =>
      el.classList.contains("chat-composer__input");
    const isInputSelection = (el) => {
      const inputs = ["input", "textarea", "select", "button"];
      const elementTagName = el?.tagName.toLowerCase();

      return (
        inputs.includes(elementTagName) ||
        !!el?.closest('[contenteditable="true"]')
      );
    };
    const performToggleChatDrawer = (event = null) => {
      if (chatStateManager.isDrawerActive) {
        appEvents.trigger("chat:toggle-close", event);
      } else {
        chatStateManager.prefersDrawer();
        router.transitionTo(chatStateManager.lastKnownChatURL || "chat");
      }
    };

    const toggleChatDrawer = (event) => {
      if (isInputSelection(event.target)) {
        return;
      }
      event.preventDefault();
      event.stopPropagation();
      performToggleChatDrawer(event);
    };

    const closeChat = (event) => {
      // when escaping from lightbox, do not close chat
      if (event.srcElement?.classList?.value?.includes("lightbox")) {
        return;
      }

      if (chatStateManager.isDrawerActive) {
        event.preventDefault();
        event.stopPropagation();
        appEvents.trigger("chat:toggle-close", event);
        return;
      }

      if (chatThreadPane.isOpened) {
        event.preventDefault();
        event.stopPropagation();
        chatThreadPane.close();
        return;
      }

      if (chatThreadListPane.isOpened) {
        event.preventDefault();
        event.stopPropagation();
        chatThreadListPane.close();
        return;
      }

      if (chatStateManager.isPinnedMessagesPaneOpen) {
        event.preventDefault();
        event.stopPropagation();
        router.transitionTo(
          "chat.channel",
          ...chatService.activeChannel.routeModels
        );
        return;
      }
    };

    const markAllChannelsRead = (event) => {
      event.preventDefault();
      event.stopPropagation();

      if (chatStateManager.isActive) {
        chatChannelsManager.markAllChannelsRead();
      }
    };

    const isChatContextActive = () =>
      Boolean(
        chatStateManager.isFullPageActive ||
        (chatStateManager.isDrawerActive && chatStateManager.isDrawerExpanded)
      );

    withPluginApi((api) => {
      api.registerCommandCenterProvider({
        id: "chat-channels",
        modes: ["default", "commands"],
        priority: 8,
        getItems(_query, context) {
          const scope = context?.scope;
          const items = [];
          const groupLabel = i18n("chat.command_center.group");
          const prioritized = isChatContextActive();

          if (!scope || scope === "default") {
            for (const channel of chatChannelsManager.allChannels || []) {
              const item = mapChatChannelToItem(channel, router, groupLabel, {
                prioritized,
                chatService,
                siteSettings,
              });
              if (item) {
                items.push(item);
              }
            }
          }

          if (
            chatService.userCanChat &&
            (siteSettings.enable_public_channels ||
              chatService.userCanDirectMessage)
          ) {
            items.push({
              id: "chat:new-message",
              label: i18n("chat.command_center.new_message"),
              icon: "plus",
              group: "chat",
              groupLabel,
              modes: ["default", "commands"],
              keywords: ["chat", "message", "channel", "dm"],
              perform: () =>
                modal.show(
                  () =>
                    import("discourse/plugins/chat/discourse/components/chat/modal/new-message")
                ),
            });
          }

          items.push({
            id: "chat:toggle-drawer",
            label: i18n("chat.command_center.toggle_drawer"),
            icon: "d-chat",
            shortcut: "-",
            group: "chat",
            groupLabel,
            modes: ["default", "commands"],
            keywords: ["chat", "drawer", "toggle"],
            perform: () => performToggleChatDrawer(),
          });

          if (chatService.userCanChat) {
            items.push({
              id: "chat:mark-all-read",
              label: i18n("chat.command_center.mark_all_read"),
              icon: "check",
              shortcut: "shift+esc",
              group: "chat",
              groupLabel,
              modes: ["default", "commands"],
              keywords: ["chat", "read", "mark", "unread", "clear"],
              perform: () => chatChannelsManager.markAllChannelsRead(),
            });

            if (siteSettings.enable_public_channels) {
              items.push({
                id: "chat:browse-channels",
                label: i18n("chat.command_center.browse_channels"),
                icon: "d-chat",
                url: getURL("/chat/browse/open"),
                group: "chat",
                groupLabel,
                modes: ["default", "commands"],
                keywords: ["chat", "browse", "channels", "discover"],
                perform: () => router.transitionTo("chat.browse.open"),
              });

              if (currentUser?.staff) {
                items.push({
                  id: "chat:create-channel",
                  label: i18n("chat.command_center.create_channel"),
                  icon: "plus",
                  group: "chat",
                  groupLabel,
                  modes: ["default", "commands"],
                  keywords: ["chat", "create", "new", "channel"],
                  perform: () =>
                    modal.show(
                      () =>
                        import("discourse/plugins/chat/discourse/components/chat/modal/create-channel")
                    ),
                });
              }
            }
          }

          if (prioritized && chatService.activeChannel) {
            const activeChannel = chatService.activeChannel;
            const channelRouteModels = activeChannel.routeModels || [
              activeChannel.slug || "-",
              activeChannel.id,
            ];
            const safeChannelUrl = (routeName) => {
              try {
                return router.urlFor(routeName, ...channelRouteModels);
              } catch {
                return null;
              }
            };

            if (chatService.userCanChat) {
              items.push(
                {
                  id: "chat:next-unread",
                  label: i18n("chat.command_center.next_unread"),
                  icon: "arrow-down",
                  shortcut: "alt+shift+down",
                  group: "contextual",
                  modes: ["default", "commands"],
                  keywords: ["chat", "unread", "next", "channel", "jump"],
                  perform: () =>
                    chatService.switchChannelUpOrDown("down", true),
                },
                {
                  id: "chat:prev-unread",
                  label: i18n("chat.command_center.prev_unread"),
                  icon: "arrow-up",
                  shortcut: "alt+shift+up",
                  group: "contextual",
                  modes: ["default", "commands"],
                  keywords: ["chat", "unread", "previous", "channel", "jump"],
                  perform: () => chatService.switchChannelUpOrDown("up", true),
                }
              );
            }

            if (siteSettings.chat_search_enabled) {
              items.push({
                id: "chat:search-in-channel",
                label: i18n("chat.command_center.search_in_channel"),
                icon: "magnifying-glass",
                group: "contextual",
                modes: ["default", "commands"],
                submenuPlaceholder: i18n(
                  "chat.command_center.search_in_channel_placeholder",
                  { channel: activeChannel.title }
                ),
                keywords: ["chat", "search", "find", "messages", "channel"],
                getChildren: async (searchQuery, _childContext, signal) => {
                  const cleanQuery = (searchQuery || "").trim();
                  if (cleanQuery.length < 2) {
                    return [];
                  }

                  const messages = await fetchChatSearchMessages(cleanQuery, {
                    channelId: activeChannel.id,
                    limit: 8,
                    signal,
                  });
                  if (signal?.aborted) {
                    return [];
                  }

                  const results = messages.map((msg) => ({
                    id: `chat:channel:${activeChannel.id}:message:${msg.id}`,
                    label: plainTextFromHtml(msg.excerpt) || msg.message || "",
                    subtitle: msg.user?.username
                      ? `@${msg.user.username}`
                      : activeChannel.title,
                    icon: "d-chat",
                    url: getURL(
                      `/chat/c/${activeChannel.slug || "-"}/${activeChannel.id}/${msg.id}`
                    ),
                    matchAll: true,
                    preserveOrder: true,
                    keywords: [
                      msg.user?.username,
                      msg.message,
                      activeChannel.title,
                    ].filter(Boolean),
                    perform: () =>
                      router.transitionTo(
                        "chat.channel.near-message",
                        ...channelRouteModels,
                        msg.id
                      ),
                  }));

                  results.push({
                    id: `chat:search-all:${cleanQuery}`,
                    label: i18n("chat.command_center.search_chat_for", {
                      query: cleanQuery,
                    }),
                    icon: "magnifying-glass",
                    url: getURL(
                      `/chat/search?q=${encodeURIComponent(cleanQuery)}`
                    ),
                    matchAll: true,
                    preserveOrder: true,
                    keywords: ["chat", "search", cleanQuery],
                    perform: () =>
                      router.transitionTo("chat.search", {
                        queryParams: { q: cleanQuery },
                      }),
                  });

                  return results;
                },
              });
            }

            if (activeChannel.threadingEnabled) {
              items.push({
                id: "chat:channel-threads",
                label: i18n("chat.command_center.channel_threads"),
                icon: "discourse-threads",
                url: safeChannelUrl("chat.channel.threads"),
                group: "contextual",
                modes: ["default", "commands"],
                keywords: ["chat", "channel", "threads"],
                perform: () =>
                  router.transitionTo(
                    "chat.channel.threads",
                    ...channelRouteModels
                  ),
              });
            }

            items.push(
              {
                id: "chat:channel-pins",
                label: i18n("chat.command_center.channel_pins"),
                icon: "thumbtack",
                url: safeChannelUrl("chat.channel.pins"),
                group: "contextual",
                modes: ["default", "commands"],
                keywords: ["chat", "channel", "pins", "pinned"],
                perform: () =>
                  router.transitionTo(
                    "chat.channel.pins",
                    ...channelRouteModels
                  ),
              },
              {
                id: "chat:channel-settings",
                label: i18n("chat.command_center.channel_settings"),
                icon: "gear",
                url: safeChannelUrl("chat.channel.info.settings"),
                group: "contextual",
                modes: ["default", "commands"],
                keywords: ["chat", "channel", "settings", "preferences"],
                perform: () =>
                  router.transitionTo(
                    "chat.channel.info.settings",
                    ...channelRouteModels
                  ),
              }
            );

            if (activeChannel.isCategoryChannel) {
              items.push({
                id: "chat:channel-members",
                label: i18n("chat.command_center.channel_members"),
                icon: "users",
                url: safeChannelUrl("chat.channel.info.members"),
                group: "contextual",
                modes: ["default", "commands"],
                keywords: ["chat", "channel", "members", "people"],
                perform: () =>
                  router.transitionTo(
                    "chat.channel.info.members",
                    ...channelRouteModels
                  ),
              });
            }
          }

          return items;
        },
      });

      api.registerCommandCenterProvider({
        id: "chat-messages-search",
        async: true,
        slow: true,
        modes: ["default"],
        priority: 42,
        async getItems(query, _context, signal) {
          if (!siteSettings.chat_search_enabled || !chatService.userCanChat) {
            return [];
          }

          const trimmed = (query || "").trim();
          if (
            !trimmed ||
            trimmed.startsWith("#") ||
            trimmed.startsWith("@") ||
            trimmed.startsWith(">")
          ) {
            return [];
          }

          const cleanTerm = trimmed.replace(/^[#@>]\s*/, "");
          if (cleanTerm.length < 2) {
            return [];
          }

          const messages = await fetchChatSearchMessages(cleanTerm, {
            limit: 5,
            signal,
          });
          if (signal?.aborted) {
            return [];
          }

          const groupLabel = i18n("chat.command_center.group");
          const items = [];
          for (const msg of messages) {
            const channelId = msg.chat_channel_id ?? msg.channel?.id;
            if (channelId == null) {
              continue;
            }

            const channelSlug = msg.channel?.slug || "-";
            const channelTitle = msg.channel?.title;
            items.push({
              id: `chat:message:${msg.id}`,
              label: plainTextFromHtml(msg.excerpt) || msg.message || "",
              subtitle:
                [
                  msg.user?.username ? `@${msg.user.username}` : null,
                  channelTitle,
                ]
                  .filter(Boolean)
                  .join(" · ") || i18n("chat.command_center.message_subtitle"),
              icon: "d-chat",
              url: getURL(`/chat/c/${channelSlug}/${channelId}/${msg.id}`),
              group: "chat",
              groupLabel,
              modes: ["default"],
              matchAll: true,
              keywords: [msg.user?.username, channelTitle, msg.message].filter(
                Boolean
              ),
            });
          }

          items.push({
            id: `chat:search-all:${cleanTerm}`,
            label: i18n("chat.command_center.search_chat_for", {
              query: cleanTerm,
            }),
            icon: "magnifying-glass",
            url: getURL(`/chat/search?q=${encodeURIComponent(cleanTerm)}`),
            group: "chat",
            groupLabel,
            modes: ["default"],
            matchAll: true,
            keywords: ["chat", "search", cleanTerm],
          });

          return items;
        },
      });

      api.registerCommandCenterProvider({
        id: "chat-channels-search",
        async: true,
        modes: ["default"],
        priority: 25,
        preload() {
          if (!chatStateManager.hasPreloadedChannels) {
            chatService
              .loadChannels({
                subscribe: chatService.userCanChat,
                silent: true,
              })
              .catch(() => {});
          }
        },
        async getItems(query, context, signal) {
          const cleanTerm = (query || "").trim().replace(/^[#@>]\s*/, "");
          const groupLabel = i18n("chat.command_center.group");

          if (!chatStateManager.hasPreloadedChannels) {
            let abortListener;
            try {
              const loadPromise = chatService
                .loadChannels({
                  subscribe: chatService.userCanChat,
                  silent: true,
                })
                .catch(() => {});
              if (signal) {
                await Promise.race([
                  loadPromise,
                  new Promise((resolve) => {
                    if (signal.aborted) {
                      resolve();
                    } else {
                      abortListener = resolve;
                      signal.addEventListener("abort", abortListener, {
                        once: true,
                      });
                    }
                  }),
                ]);
              } else {
                await loadPromise;
              }
            } catch {
              // Ignore preload failure and continue with channel search if available.
            } finally {
              if (abortListener) {
                signal?.removeEventListener("abort", abortListener);
              }
            }
          }

          if (!cleanTerm || signal?.aborted) {
            return [];
          }

          const prioritized = isChatContextActive();
          const seenIds = new Set();
          const items = [];
          const addMatchingItem = (item) => {
            if (
              !item ||
              seenIds.has(item.id) ||
              (context?.scoreCommandItem &&
                !context.scoreCommandItem(item, cleanTerm))
            ) {
              return;
            }
            seenIds.add(item.id);
            items.push(item);
          };

          for (const channel of chatChannelsManager.allChannels || []) {
            addMatchingItem(
              mapChatChannelToItem(channel, router, groupLabel, {
                prioritized,
                chatService,
                siteSettings,
              })
            );
          }

          if (!chatService.userCanChat) {
            return items;
          }

          let request;
          const abortHandler = () => request?.abort?.();
          signal?.addEventListener("abort", abortHandler, { once: true });

          try {
            request = ajax("/chat/api/chatables", {
              data: {
                term: cleanTerm,
                include_users: false,
                include_groups: false,
                include_category_channels: true,
                include_direct_message_channels: true,
              },
            });

            const results = await request;
            if (signal?.aborted || !results) {
              return items;
            }

            const remoteChannels = [
              ...(results.category_channels || []),
              ...(results.direct_message_channels || []),
            ];

            for (const entry of remoteChannels) {
              const model = entry?.model;
              if (!model) {
                continue;
              }
              const channel =
                model instanceof ChatChannel
                  ? model
                  : ChatChannel.create(model);
              addMatchingItem(
                mapChatChannelToItem(channel, router, groupLabel, {
                  prioritized,
                  chatService,
                  siteSettings,
                })
              );
            }
          } catch {
            // Keep locally loaded channels when chatables search fails or aborts.
          } finally {
            signal?.removeEventListener("abort", abortHandler);
          }

          return items;
        },
      });

      if (!chatService.userCanChat) {
        return;
      }

      api.registerValueTransformer(
        "command-center-entity-actions",
        ({ value, context: transformerContext }) => {
          if (!chatService.userCanChat || !chatService.userCanDirectMessage) {
            return value;
          }

          const { type, entity } = transformerContext || {};
          const actions = [...value];

          if (type === "user" && entity?.username) {
            actions.splice(Math.min(1, actions.length), 0, {
              id: `chat:dm:user:${entity.username}`,
              label: i18n("chat.command_center.chat_with_user", {
                username: entity.username,
              }),
              icon: "d-chat",
              keywords: [
                "chat",
                "dm",
                "direct message",
                entity.username,
                entity.name,
              ].filter(Boolean),
              perform: () =>
                openValidatedDm({
                  type: "user",
                  identifier: entity.username,
                  unavailableMessage: i18n(
                    "chat.command_center.user_cannot_chat",
                    { username: entity.username }
                  ),
                  targets: { usernames: [entity.username] },
                  allowSelf:
                    entity.username.toLowerCase() ===
                    currentUser?.username?.toLowerCase(),
                  isTargetEligible: (chatable) => Boolean(chatable?.enabled),
                  chatService,
                  currentUser,
                  dialog,
                  router,
                }),
            });
          } else if (type === "group" && entity?.name) {
            const displayName = entity.fullName || entity.name;
            actions.splice(Math.min(1, actions.length), 0, {
              id: `chat:dm:group:${entity.name}`,
              label: i18n("chat.command_center.chat_with_group", {
                group: displayName,
              }),
              icon: "d-chat",
              keywords: [
                "chat",
                "dm",
                "direct message",
                entity.name,
                displayName,
              ].filter(Boolean),
              perform: () =>
                openValidatedDm({
                  type: "group",
                  identifier: entity.name,
                  unavailableMessage: i18n(
                    "chat.command_center.group_cannot_chat",
                    { group: displayName }
                  ),
                  targets: { groups: [entity.name] },
                  isTargetEligible: (chatable) =>
                    Boolean(chatable?.enabled) &&
                    (chatable.model?.chat_enabled_user_count ?? 0) >= 1,
                  chatService,
                  currentUser,
                  dialog,
                  router,
                }),
            });
          }

          return actions;
        }
      );

      api.registerValueTransformer(
        "command-center-allow-in-editable",
        ({ value, context: { target } }) => {
          if (value) {
            return true;
          }

          return Boolean(target?.closest?.(".chat-composer__input"));
        }
      );

      api.addKeyboardShortcut(
        `${PLATFORM_KEY_MODIFIER}+k`,
        openQuickChannelSelector,
        {
          global: true,
          context: () => !siteSettings.enable_command_center,
          ...(siteSettings.enable_command_center
            ? {}
            : {
                help: {
                  category: "chat",
                  name: "chat.keyboard_shortcuts.open_quick_channel_selector",
                  definition: {
                    keys1: ["meta", "k"],
                    keysDelimiter: "plus",
                  },
                },
              }),
        }
      );
      api.addKeyboardShortcut("alt+up", handleMoveUpShortcut, {
        global: true,
        help: {
          category: "chat",
          name: "chat.keyboard_shortcuts.switch_channel_arrows",
          definition: {
            keys1: ["alt", "&uarr;"],
            keys2: ["alt", "&darr;"],
            keysDelimiter: "plus",
            shortcutsDelimiter: "slash",
          },
        },
      });

      api.addKeyboardShortcut("alt+down", handleMoveDownShortcut, {
        global: true,
      });

      api.addKeyboardShortcut("alt+shift+up", handleMoveUpUnreadShortcut, {
        global: true,
        help: {
          category: "chat",
          name: "chat.keyboard_shortcuts.switch__unread_channel_arrows",
          definition: {
            keys1: ["alt", "shift", "&uarr;"],
            keys2: ["alt", "shift", "&darr;"],
            keysDelimiter: "plus",
            shortcutsDelimiter: "newline",
          },
        },
      });

      api.addKeyboardShortcut("alt+shift+down", handleMoveDownUnreadShortcut, {
        global: true,
      });

      // bound by the composer's editor
      for (const [keys, name] of [
        [["meta", "b"], "composer_bold"],
        [["meta", "i"], "composer_italic"],
        [["meta", "e"], "composer_code"],
        [["meta", "l"], "open_insert_link_modal"],
        ...(siteSettings.enable_composer_picker_and_rich_chat
          ? [[["meta", "shift", "f"], "composer_formatting_bar"]]
          : []),
      ]) {
        api.addKeyboardShortcutHelp({
          category: "chat",
          name: `chat.keyboard_shortcuts.${name}`,
          definition: { keys1: keys, keysDelimiter: "plus" },
        });
      }
      api.addKeyboardShortcut(`-`, (event) => toggleChatDrawer(event), {
        global: true,
        help: {
          category: "chat",
          name: "chat.keyboard_shortcuts.drawer_toggle",
          definition: {
            keys1: ["-"],
          },
        },
      });
      api.addKeyboardShortcut("esc", (event) => closeChat(event), {
        global: true,
        help: {
          category: "chat",
          name: "chat.keyboard_shortcuts.drawer_close",
          definition: {
            keys1: ["esc"],
          },
        },
      });
      api.addKeyboardShortcut(
        `shift+esc`,
        (event) => markAllChannelsRead(event),
        {
          global: true,
          help: {
            category: "chat",
            name: "chat.keyboard_shortcuts.mark_all_channels_read",
            definition: {
              keys1: ["shift", "esc"],
              keysDelimiter: "plus",
            },
          },
        }
      );
    });
  },
};
