import DoNotDisturbModal from "discourse/components/modal/do-not-disturb";
import KeyboardShortcutsHelp from "discourse/components/modal/keyboard-shortcuts-help";
import UpsertHyperlink from "discourse/components/modal/upsert-hyperlink";
import UserStatusModal from "discourse/components/modal/user-status";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import {
  interfaceLanguageOptions,
  languageSwitcherEnabled,
  LOCALE_COOKIE,
  LOCALE_COOKIE_EXPIRY,
} from "discourse/lib/content-localization";
import cookie from "discourse/lib/cookie";
import getURL from "discourse/lib/get-url";
import { NotificationLevels } from "discourse/lib/notification-levels";
import { isValidSearchTerm, searchForTerm } from "discourse/lib/search";
import { applyValueTransformer } from "discourse/lib/transformer";
import { userPath } from "discourse/lib/url";
import { clipboardCopy } from "discourse/lib/utilities";
import Category from "discourse/models/category";
import Composer from "discourse/models/composer";
import Topic from "discourse/models/topic";
import { stripHtml } from "discourse/static/command-center/providers/admin-nav-index";
import { buildCategoryPrefix } from "discourse/static/command-center/providers/navigation-provider";
import { awaitAbortable } from "discourse/static/command-center/providers/search-provider";
import {
  buildTagUrl,
  sanitizeCommandUrl,
} from "discourse/static/command-center/url-utils";
import I18n, { i18n } from "discourse-i18n";

function resolveCreateTopicTargetCategory(context) {
  const { category, siteSettings } = context;
  if (!category) {
    return null;
  }

  if (category.canCreateTopic) {
    return category;
  }

  if (siteSettings?.default_subcategory_on_read_only_category) {
    return category.subcategoryWithCreateTopicPermission || null;
  }

  return null;
}

function canCreateTopic(context) {
  const { currentUser, discovery } = context;
  return Boolean(
    discovery?.topicCreator?.canCreate?.() ?? currentUser?.can_create_topic
  );
}

function canCreateTopicInCategory(context) {
  const { category, currentUser, discovery, tag } = context;
  if (!category) {
    return canCreateTopic(context);
  }

  const targetCategory = resolveCreateTopicTargetCategory(context);
  if (!currentUser?.can_create_topic || !targetCategory) {
    return false;
  }

  if (discovery?.topicCreator) {
    return Boolean(discovery.topicCreator.canCreate());
  }

  return applyValueTransformer("can-create-topic-button", true, {
    category,
    tag: tag || null,
    createTopicDisabled: false,
  });
}

function performCreateTopic(context) {
  const { composer, discovery, tag } = context;
  if (discovery?.topicCreator) {
    return discovery.topicCreator.create();
  }

  const targetCategory = resolveCreateTopicTargetCategory(context);
  const tagName =
    tag?.name && !["none", "all"].includes(tag.name) ? tag.name : undefined;

  return composer.openNewTopic({
    category: targetCategory,
    ...(tagName ? { tags: tagName } : {}),
  });
}

function canSwitchLanguage(siteSettings, currentUser) {
  if (!siteSettings || !languageSwitcherEnabled(siteSettings)) {
    return false;
  }

  switch (siteSettings.content_localization_language_switcher) {
    case "anonymous":
      return !currentUser;
    case "all":
      return true;
    default:
      return false;
  }
}

function buildScopedSearchSubMenu({
  id,
  label,
  placeholder,
  searchQualifier,
  fullSearchLabelKey,
  fullSearchLabelArgs = {},
  keywords,
  context,
  labelAsPost = false,
}) {
  const { router, siteSettings } = context;

  return {
    id,
    label,
    icon: "magnifying-glass",
    group: "contextual",
    modes: ["default", "commands"],
    submenuPlaceholder: placeholder,
    keywords,
    getChildren: async (query, childContext, signal) => {
      const trimmed = query.trim();
      const qualified = trimmed
        ? `${trimmed} ${searchQualifier}`
        : searchQualifier;
      const fullSearchUrl = getURL(
        `/search?q=${encodeURIComponent(qualified)}`
      );

      if (
        !trimmed ||
        !siteSettings ||
        !isValidSearchTerm(trimmed, siteSettings)
      ) {
        return [
          {
            id: `${id}:full`,
            label: i18n(fullSearchLabelKey, {
              ...fullSearchLabelArgs,
              query: trimmed || searchQualifier,
            }),
            icon: "magnifying-glass",
            url: fullSearchUrl,
            matchAll: true,
            preserveOrder: true,
            perform: () =>
              router?.transitionTo("full-page-search", {
                queryParams: { q: qualified },
              }),
          },
        ];
      }

      const results = await awaitAbortable(searchForTerm(qualified), signal);
      if (signal?.aborted) {
        return [];
      }

      const items = [];
      for (const post of (results?.posts || []).slice(0, 8)) {
        const postTopic = post.topic || childContext?.topic;
        const postUrl =
          sanitizeCommandUrl(post.url) ||
          (postTopic
            ? getURL(
                `/t/${postTopic.slug || "-"}/${postTopic.id}/${post.post_number || 1}`
              )
            : null);
        if (!postUrl) {
          continue;
        }

        const postLabel = i18n("command_center.actions.post_number_by_user", {
          number: post.post_number,
          username: post.username,
        });
        const itemLabel = labelAsPost
          ? postLabel
          : postTopic?.title || postLabel;
        const subtitle =
          stripHtml(post.blurb || "") ||
          (post.username ? `@${post.username}` : undefined);

        items.push({
          id: `${id}:post:${post.id || `${postTopic?.id}-${post.post_number}`}`,
          label: itemLabel,
          ...(subtitle ? { subtitle } : {}),
          icon: "comment",
          url: postUrl,
          matchAll: true,
          preserveOrder: true,
        });
      }

      items.push({
        id: `${id}:full`,
        label: i18n(fullSearchLabelKey, {
          ...fullSearchLabelArgs,
          query: trimmed,
        }),
        icon: "magnifying-glass",
        url: fullSearchUrl,
        matchAll: true,
        preserveOrder: true,
        perform: () =>
          router?.transitionTo("full-page-search", {
            queryParams: { q: qualified },
          }),
      });

      return items;
    },
  };
}

function buildTopicActions(context) {
  const { a11y, currentUser, owner, siteSettings, topic } = context;
  if (!topic) {
    return [];
  }

  const topicController = owner.lookup("controller:topic");
  const nestedController = owner.lookup("controller:nested");
  const topicRoute = owner.lookup("route:topic");
  const isNestedView = Boolean(
    nestedController?.topic && nestedController.topic.id === topic.id
  );
  const invokeTopicRouteAction = (actionName) => {
    if (isNestedView && topicRoute?.send) {
      return topicRoute.send(actionName);
    }
    return topicController?.send(actionName);
  };
  const details = topic.details;
  const items = [];

  if (details?.can_create_post && topicController) {
    items.push({
      id: "topic:reply",
      label: i18n("command_center.actions.reply_to_topic"),
      icon: "reply",
      shortcut: "shift+r",
      group: "contextual",
      modes: ["default", "commands"],
      keywords: ["reply", "post", "respond"],
      perform: () => topicController.send("replyToPost"),
    });
  }

  if (details?.can_edit && (topicController || isNestedView)) {
    items.push({
      id: "topic:edit",
      label: i18n("command_center.actions.edit_topic"),
      icon: "pencil",
      group: "contextual",
      modes: ["default", "commands"],
      keywords: ["edit", "title", "category", "tags", "rename"],
      perform: () => {
        if (isNestedView && nestedController?.startEditingTopic) {
          return nestedController.startEditingTopic();
        }
        return topicController.send("editTopic");
      },
    });
  }

  if (details?.can_edit && !topic.isPrivateMessage) {
    items.push({
      id: "topic:move-to-category",
      label: i18n("command_center.actions.move_to_category"),
      icon: "folder",
      group: "contextual",
      modes: ["default", "commands"],
      submenuPlaceholder: i18n(
        "command_center.actions.move_to_category_placeholder"
      ),
      keywords: ["move", "category", "recategorize"],
      getChildren: (_query, childContext) => {
        const categories = childContext?.site?.categories || [];
        const categoriesById = new Map(
          categories
            .filter((category) => category?.id != null)
            .map((category) => [category.id, category])
        );

        return categories
          .filter(
            (category) =>
              category?.id != null &&
              (category.canCreateTopic !== false ||
                category.id === topic.category_id)
          )
          .map((category) => {
            const parentCategory =
              category.parentCategory ||
              (category.parent_category_id != null
                ? categoriesById.get(category.parent_category_id)
                : null);

            return {
              id: `topic:move-category:${category.id}`,
              label: category.name,
              subtitle:
                parentCategory?.name ||
                i18n("command_center.subtitles.category"),
              icon: "hashtag",
              color: category.color,
              ...buildCategoryPrefix(category, parentCategory, childContext),
              active: category.id === topic.category_id,
              keywords: [
                category.slug,
                parentCategory?.name,
                "category",
              ].filter(Boolean),
              perform: () => {
                if (category.id === topic.category_id) {
                  return;
                }
                return Topic.update(
                  topic,
                  { category_id: category.id },
                  { fastEdit: true }
                ).catch(popupAjaxError);
              },
            };
          });
      },
    });

    if (siteSettings?.tagging_enabled && context.site?.can_tag_topics) {
      items.push({
        id: "topic:add-tag",
        label: i18n("command_center.actions.add_tag"),
        icon: "tag",
        group: "contextual",
        modes: ["default", "commands"],
        submenuPlaceholder: i18n("command_center.actions.add_tag_placeholder"),
        keywords: ["tag", "add", "label"],
        getChildren: async (query, _childContext, signal) => {
          const existingTags = topic.tags || [];
          const existingTagIds = existingTags
            .map((tag) => (typeof tag === "object" ? tag?.id : null))
            .filter((id) => id != null);
          const legacyTagNames = existingTags.filter(
            (tag) => typeof tag === "string"
          );
          const existingNames = existingTags
            .map((tag) => (typeof tag === "string" ? tag : tag?.name))
            .filter(Boolean);
          const existingSet = new Set(
            existingNames.map((name) => name.toLowerCase())
          );

          const data = {
            q: query.trim(),
            categoryId: topic.category_id,
            filterForInput: true,
          };
          if (existingTagIds.length) {
            data.selected_tag_ids = existingTagIds;
          }
          if (legacyTagNames.length) {
            data.selected_tags = legacyTagNames;
          }

          let response;
          try {
            response = await awaitAbortable(
              ajax("/tags/filter/search", { data }),
              signal
            );
          } catch {
            return [];
          }

          if (signal?.aborted || !response) {
            return [];
          }

          const itemsList = [];
          for (const entry of response.results || []) {
            const rawName = entry?.name || entry?.text;
            if (!rawName) {
              continue;
            }
            const tagName = rawName.endsWith("::tag")
              ? rawName.slice(0, -5)
              : rawName;
            if (existingSet.has(tagName.toLowerCase())) {
              continue;
            }

            itemsList.push({
              id: `topic:add-tag:${tagName}`,
              label: tagName,
              subtitle: i18n("command_center.subtitles.tag"),
              icon: "tag",
              matchAll: true,
              preserveOrder: true,
              keywords: [tagName, entry.slug, "tag"].filter(Boolean),
              perform: () =>
                Topic.update(
                  topic,
                  {
                    tags: [
                      ...existingTags,
                      entry.id != null
                        ? { id: entry.id, name: tagName }
                        : tagName,
                    ],
                  },
                  { fastEdit: true }
                ).catch(popupAjaxError),
            });
          }

          return itemsList;
        },
      });
    }
  }

  if (currentUser && topicController) {
    items.push({
      id: "topic:bookmark",
      label: topic.bookmarked
        ? i18n("command_center.actions.edit_topic_bookmark")
        : i18n("command_center.actions.bookmark_topic"),
      icon: "bookmark",
      shortcut: "f",
      group: "contextual",
      modes: ["default", "commands"],
      keywords: ["bookmark", "save"],
      perform: () => topicController.send("toggleBookmark"),
    });
  }

  if (
    topic.isPrivateMessage &&
    currentUser?.can_send_private_messages &&
    topicController
  ) {
    items.push({
      id: "topic:archive-pm",
      label: topic.message_archived
        ? i18n("command_center.actions.unarchive_pm")
        : i18n("command_center.actions.archive_pm"),
      icon: topic.message_archived ? "inbox" : "box-archive",
      shortcut: "a",
      group: "contextual",
      modes: ["default", "commands"],
      keywords: ["archive", "inbox", "message", "pm"],
      perform: () => topicController.send("toggleArchiveMessage"),
    });
  }

  if (currentUser?.user_option?.enable_defer && topicController) {
    items.push({
      id: "topic:defer",
      label: i18n("command_center.actions.defer_topic"),
      icon: "circle",
      shortcut: "shift+u",
      group: "contextual",
      modes: ["default", "commands"],
      keywords: ["defer", "unread", "later"],
      perform: () => topicController.send("deferTopic"),
    });
  }

  if (details?.can_flag_topic && !topic.isPrivateMessage && topicController) {
    items.push({
      id: "topic:flag",
      label: i18n("command_center.actions.flag_topic"),
      icon: "flag",
      group: "contextual",
      modes: ["default", "commands"],
      keywords: ["flag", "report", "moderate"],
      perform: () => invokeTopicRouteAction("showFlagTopic"),
    });
  }

  if (
    (siteSettings?.max_prints_per_hour_per_user ?? 1) > 0 &&
    typeof topicController?.print === "function"
  ) {
    items.push({
      id: "topic:print",
      label: i18n("command_center.actions.print_topic"),
      icon: "file-lines",
      shortcut: "mod+p",
      group: "contextual",
      modes: ["default", "commands"],
      keywords: ["print", "pdf", "export"],
      perform: () => topicController.print(),
    });
  }

  items.push({
    id: "topic:copy-link",
    label: i18n("command_center.actions.copy_topic_link"),
    icon: "link",
    group: "contextual",
    modes: ["default", "commands"],
    keywords: ["copy", "url", "link", "share"],
    perform: () => {
      clipboardCopy(window.location.origin + getURL(topic.url));
      a11y?.announce(i18n("command_center.copied_link"));
    },
  });

  if (document.querySelector("#topic-footer-buttons button.share-and-invite")) {
    items.push({
      id: "topic:share",
      label: i18n("command_center.actions.share_topic"),
      icon: "share",
      shortcut: "shift+s",
      group: "contextual",
      modes: ["default", "commands"],
      keywords: ["share", "invite"],
      perform: () =>
        document
          .querySelector("#topic-footer-buttons button.share-and-invite")
          ?.click(),
    });
  }

  if (currentUser && details?.updateNotifications) {
    const currentLevel = details.notification_level;
    items.push({
      id: "topic:notifications",
      label: i18n("command_center.actions.topic_notifications"),
      icon: "bell",
      group: "contextual",
      modes: ["default", "commands"],
      keywords: ["watch", "track", "mute", "notifications", "tracking"],
      children: [
        {
          id: "topic:notify-watching",
          label: i18n("command_center.actions.tracking_watching"),
          icon: "discourse-bell-exclamation",
          shortcut: "m w",
          active: currentLevel === NotificationLevels.WATCHING,
          perform: () =>
            Promise.resolve(
              details.updateNotifications(NotificationLevels.WATCHING)
            ).catch(popupAjaxError),
        },
        {
          id: "topic:notify-tracking",
          label: i18n("command_center.actions.tracking_tracking"),
          icon: "bell",
          shortcut: "m t",
          active: currentLevel === NotificationLevels.TRACKING,
          perform: () =>
            Promise.resolve(
              details.updateNotifications(NotificationLevels.TRACKING)
            ).catch(popupAjaxError),
        },
        {
          id: "topic:notify-regular",
          label: i18n("command_center.actions.tracking_regular"),
          icon: "far-bell",
          shortcut: "m r",
          active: currentLevel === NotificationLevels.REGULAR,
          perform: () =>
            Promise.resolve(
              details.updateNotifications(NotificationLevels.REGULAR)
            ).catch(popupAjaxError),
        },
        {
          id: "topic:notify-muted",
          label: i18n("command_center.actions.tracking_muted"),
          icon: "discourse-bell-slash",
          shortcut: "m m",
          active: currentLevel === NotificationLevels.MUTED,
          perform: () =>
            Promise.resolve(
              details.updateNotifications(NotificationLevels.MUTED)
            ).catch(popupAjaxError),
        },
      ],
    });
  }

  if (topicController) {
    if (topic.highest_post_number > 1) {
      items.push({
        id: "topic:jump-to-post",
        label: i18n("command_center.actions.jump_to_post"),
        icon: "hashtag",
        shortcut: "#",
        group: "contextual",
        modes: ["default", "commands"],
        submenuPlaceholder: i18n(
          "command_center.actions.jump_to_post_placeholder"
        ),
        keywords: ["jump", "post", "number", "goto"],
        getChildren: (query) => {
          const trimmed = query.trim();
          const match = trimmed.match(/^#?(\d+)$/);
          if (match) {
            const parsed = Number(match[1]);
            const target = Math.max(
              1,
              Math.min(parsed, topic.highest_post_number || parsed)
            );
            return [
              {
                id: `topic:jump-post:${target}`,
                label: i18n("command_center.actions.jump_to_post_number", {
                  number: target,
                }),
                icon: "hashtag",
                matchAll: true,
                preserveOrder: true,
                perform: () => topicController.send("jumpToPost", target),
              },
            ];
          }

          const quickJumps = [
            {
              id: "topic:jump-post:first",
              label: i18n("command_center.actions.jump_to_first_post"),
              icon: "angles-up",
              shortcut: "home",
              perform: () => topicController.send("jumpTop"),
            },
            {
              id: "topic:jump-post:last",
              label: i18n("command_center.actions.jump_to_last_post"),
              icon: "angles-down",
              shortcut: "end",
              perform: () =>
                topicController.send("jumpToPost", topic.highest_post_number),
            },
            {
              id: "topic:jump-post:prompt",
              label: i18n("command_center.actions.jump_to_post_prompt"),
              icon: "hashtag",
              perform: () => topicController.send("jumpToPostPrompt"),
            },
          ];

          if (currentUser) {
            quickJumps.splice(1, 0, {
              id: "topic:jump-post:unread",
              label: i18n("command_center.actions.jump_to_unread_post"),
              icon: "arrow-down",
              shortcut: "shift+l",
              perform: () => topicController.send("jumpUnread"),
            });
          }

          return quickJumps;
        },
      });
    }

    items.push(
      {
        id: "topic:first-post",
        label: i18n("command_center.actions.jump_to_first_post"),
        icon: "angles-up",
        shortcut: "home",
        group: "contextual",
        modes: ["default", "commands"],
        keywords: ["top", "first", "start"],
        perform: () => topicController.send("jumpTop"),
      },
      {
        id: "topic:last-post",
        label: i18n("command_center.actions.jump_to_last_post"),
        icon: "angles-down",
        shortcut: "end",
        group: "contextual",
        modes: ["default", "commands"],
        keywords: ["bottom", "last", "end"],
        perform: () =>
          topic.highest_post_number
            ? topicController.send("jumpToPost", topic.highest_post_number)
            : topicController.send("jumpEnd"),
      }
    );

    if (currentUser) {
      items.push({
        id: "topic:unread-post",
        label: i18n("command_center.actions.jump_to_unread_post"),
        icon: "arrow-down",
        shortcut: "shift+l",
        group: "contextual",
        modes: ["default", "commands"],
        keywords: ["unread", "jump"],
        perform: () => topicController.send("jumpUnread"),
      });
    }
  }

  if (context.site?.can_search !== false) {
    items.push(
      buildScopedSearchSubMenu({
        id: "topic:search-in-topic",
        label: i18n("command_center.actions.search_this_topic"),
        placeholder: i18n(
          "command_center.actions.search_this_topic_placeholder"
        ),
        searchQualifier: `topic:${topic.id}`,
        fullSearchLabelKey: "command_center.actions.search_this_topic_all",
        keywords: ["search", "topic", "find"],
        context,
        labelAsPost: true,
      })
    );
  }

  if (currentUser?.canSetTopicTimer && topicController) {
    items.push({
      id: "topic:timer",
      label: i18n("command_center.actions.set_topic_timer"),
      icon: "far-clock",
      group: "contextual",
      modes: ["default", "commands"],
      keywords: ["timer", "schedule", "auto-close", "topic"],
      perform: () => invokeTopicRouteAction("showTopicTimerModal"),
    });
  }

  if (
    (currentUser?.canManageTopic || details?.can_moderate_category) &&
    topicController
  ) {
    if (details?.can_delete) {
      items.push({
        id: "topic:delete",
        label: i18n("command_center.actions.delete_topic"),
        icon: "trash-can",
        group: "contextual",
        modes: ["default", "commands"],
        keywords: ["delete", "remove", "topic"],
        perform: () => topicController.send("deleteTopic"),
      });
    } else if (details?.can_recover) {
      items.push({
        id: "topic:recover",
        label: i18n("command_center.actions.recover_topic"),
        icon: "arrow-rotate-left",
        group: "contextual",
        modes: ["default", "commands"],
        keywords: ["recover", "undelete", "restore", "topic"],
        perform: () => topicController.send("recoverTopic"),
      });
    }
  }

  if (currentUser?.canManageTopic && topicController) {
    if (details?.can_pin_unpin_topic && !topic.isPrivateMessage) {
      items.push({
        id: "topic:pin",
        label: topic.pinned_at
          ? i18n("command_center.actions.unpin_topic")
          : i18n("command_center.actions.pin_topic"),
        icon: "thumbtack",
        shortcut: "shift+p",
        group: "contextual",
        modes: ["default", "commands"],
        keywords: ["pin", "unpin", "banner"],
        perform: () => invokeTopicRouteAction("showFeatureTopic"),
      });
    }

    if (details?.can_close_topic) {
      items.push({
        id: "topic:close",
        label: topic.closed
          ? i18n("command_center.actions.open_topic")
          : i18n("command_center.actions.close_topic"),
        icon: topic.closed ? "unlock" : "lock",
        group: "contextual",
        modes: ["default", "commands"],
        keywords: ["close", "open", "lock", "unlock"],
        perform: () => topicController.send("toggleClosed"),
      });
    }

    if (details?.can_archive_topic && !topic.isPrivateMessage) {
      items.push({
        id: "topic:archive",
        label: topic.archived
          ? i18n("command_center.actions.unarchive_topic")
          : i18n("command_center.actions.archive_topic"),
        icon: "box-archive",
        group: "contextual",
        modes: ["default", "commands"],
        keywords: ["archive", "unarchive"],
        perform: () => topicController.send("toggleArchived"),
      });
    }

    if (details?.can_toggle_topic_visibility) {
      items.push({
        id: "topic:visibility",
        label: topic.visible
          ? i18n("command_center.actions.make_unlisted")
          : i18n("command_center.actions.make_listed"),
        icon: topic.visible ? "eye-slash" : "eye",
        group: "contextual",
        modes: ["default", "commands"],
        keywords: ["unlisted", "listed", "visibility"],
        perform: () => topicController.send("toggleVisibility"),
      });
    }

    if (details?.can_convert_topic) {
      items.push({
        id: "topic:convert",
        label: topic.isPrivateMessage
          ? i18n("command_center.actions.convert_to_public")
          : i18n("command_center.actions.convert_to_pm"),
        icon: topic.isPrivateMessage ? "comment" : "envelope",
        group: "contextual",
        modes: ["default", "commands"],
        keywords: ["convert", "public", "private", "pm", "message"],
        perform: () =>
          topicController.send(
            topic.isPrivateMessage
              ? "convertToPublicTopic"
              : "convertToPrivateMessage"
          ),
      });
    }

    items.push(
      {
        id: "topic:slow-mode",
        label: i18n("command_center.actions.slow_mode"),
        icon: "hourglass-start",
        group: "contextual",
        modes: ["default", "commands"],
        keywords: ["slow mode", "rate limit", "throttle"],
        perform: () => invokeTopicRouteAction("showTopicSlowModeUpdate"),
      },
      {
        id: "topic:reset-bump",
        label: i18n("command_center.actions.reset_bump_date"),
        icon: "anchor",
        group: "contextual",
        modes: ["default", "commands"],
        keywords: ["bump", "reset", "date"],
        perform: () => topicController.send("resetBumpDate"),
      }
    );

    if (currentUser.staff) {
      items.push(
        {
          id: "topic:change-timestamp",
          label: i18n("command_center.actions.change_timestamp"),
          icon: "calendar-days",
          group: "contextual",
          modes: ["default", "commands"],
          keywords: ["timestamp", "date", "time", "change"],
          perform: () => invokeTopicRouteAction("showChangeTimestamp"),
        },
        {
          id: "topic:moderation-history",
          label: i18n("command_center.actions.topic_moderation_history"),
          icon: "list",
          url: getURL(`/review?topic_id=${topic.id}&status=all`),
          group: "contextual",
          modes: ["default", "commands"],
          keywords: ["moderation", "history", "review", "flags", "log"],
        }
      );
    }

    const extraButtonsService = owner.lookup(
      "service:admin-topic-menu-buttons"
    );
    for (const callback of extraButtonsService?.callbacks || []) {
      const button = callback(topic);
      const label =
        button?.translatedLabel || (button?.label ? i18n(button.label) : null);

      if (button?.action && label) {
        items.push({
          id: `topic:extra:${label}`,
          label,
          icon: button.icon || "wrench",
          group: "contextual",
          modes: ["default", "commands"],
          keywords: ["topic", "admin", label],
          perform: () => button.action(),
        });
      }
    }

    if (document.querySelector(".toggle-admin-menu")) {
      items.push({
        id: "topic:admin-menu",
        label: i18n("command_center.actions.open_topic_admin_menu"),
        icon: "wrench",
        shortcut: "shift+a",
        group: "contextual",
        modes: ["default", "commands"],
        keywords: ["admin", "staff", "wrench"],
        perform: () => document.querySelector(".toggle-admin-menu")?.click(),
      });
    }
  }

  return items;
}

function buildNotificationLevelChildren(idPrefix, currentLevel, onSelect) {
  return [
    {
      id: `${idPrefix}:watching`,
      label: i18n("command_center.actions.tracking_watching"),
      icon: "discourse-bell-exclamation",
      active: currentLevel === NotificationLevels.WATCHING,
      perform: () => onSelect(NotificationLevels.WATCHING),
    },
    {
      id: `${idPrefix}:tracking`,
      label: i18n("command_center.actions.tracking_tracking"),
      icon: "bell",
      active: currentLevel === NotificationLevels.TRACKING,
      perform: () => onSelect(NotificationLevels.TRACKING),
    },
    {
      id: `${idPrefix}:watching-first-post`,
      label: i18n("command_center.actions.tracking_watching_first_post"),
      icon: "discourse-bell-one",
      active: currentLevel === NotificationLevels.WATCHING_FIRST_POST,
      perform: () => onSelect(NotificationLevels.WATCHING_FIRST_POST),
    },
    {
      id: `${idPrefix}:regular`,
      label: i18n("command_center.actions.tracking_regular"),
      icon: "far-bell",
      active: currentLevel === NotificationLevels.REGULAR,
      perform: () => onSelect(NotificationLevels.REGULAR),
    },
    {
      id: `${idPrefix}:muted`,
      label: i18n("command_center.actions.tracking_muted"),
      icon: "discourse-bell-slash",
      active: currentLevel === NotificationLevels.MUTED,
      perform: () => onSelect(NotificationLevels.MUTED),
    },
  ];
}

function buildCategoryActions(context) {
  const { a11y, category, composer, currentUser } = context;
  if (!category) {
    return [];
  }

  const items = [];

  const targetCategory = resolveCreateTopicTargetCategory(context);
  if (
    targetCategory &&
    canCreateTopicInCategory(context) &&
    (context.discovery?.topicCreator || composer)
  ) {
    items.push({
      id: `category:new-topic:${targetCategory.id}`,
      label: i18n("command_center.actions.new_topic_in_category", {
        category: targetCategory.name,
      }),
      icon: "plus",
      shortcut: "c",
      group: "contextual",
      modes: ["default", "commands"],
      keywords: Array.from(
        new Set(
          ["create", "new", "topic", category.name, targetCategory.name].filter(
            Boolean
          )
        )
      ),
      perform: () => performCreateTopic(context),
    });
  }

  if (currentUser && typeof category.setNotification === "function") {
    const isIndirectlyMuted =
      currentUser.indirectly_muted_category_ids?.includes(category.id);
    const currentLevel = isIndirectlyMuted
      ? NotificationLevels.MUTED
      : category.notification_level;

    items.push({
      id: `category:notifications:${category.id}`,
      label: i18n("command_center.actions.category_notifications"),
      icon: "bell",
      group: "contextual",
      modes: ["default", "commands"],
      keywords: [
        "watch",
        "track",
        "mute",
        "notifications",
        "category",
        category.name,
      ],
      children: buildNotificationLevelChildren(
        `category:notify:${category.id}`,
        currentLevel,
        (level) =>
          Promise.resolve(category.setNotification(level)).catch(popupAjaxError)
      ),
    });
  }

  if (context.site?.can_search !== false && category.slug) {
    const categoryQualifier = category.parentCategory?.slug
      ? `#${category.parentCategory.slug}:${category.slug}`
      : `#${category.slug}`;

    items.push(
      buildScopedSearchSubMenu({
        id: `category:search:${category.id}`,
        label: i18n("command_center.actions.search_this_category", {
          category: category.name,
        }),
        placeholder: i18n(
          "command_center.actions.search_this_category_placeholder",
          { category: category.name }
        ),
        searchQualifier: categoryQualifier,
        fullSearchLabelKey: "command_center.actions.search_this_category_all",
        fullSearchLabelArgs: { category: category.name },
        keywords: ["search", "category", "find", category.name],
        context,
      })
    );
  }

  const categoryUrl =
    sanitizeCommandUrl(category.url) ||
    (category.slug ? getURL(`/c/${category.slug}/${category.id}`) : null);
  if (categoryUrl) {
    items.push({
      id: `category:copy-link:${category.id}`,
      label: i18n("command_center.actions.copy_category_link"),
      icon: "link",
      group: "contextual",
      modes: ["default", "commands"],
      keywords: ["copy", "url", "link", "category", category.name],
      perform: () => {
        clipboardCopy(window.location.origin + categoryUrl);
        a11y?.announce(i18n("command_center.copied_category_link"));
      },
    });
  }

  if (currentUser?.admin || category.can_edit) {
    const url = getURL(`/c/${Category.slugFor(category)}/edit`);
    items.push({
      id: `category:edit:${category.id}`,
      label: i18n("command_center.actions.edit_category"),
      icon: "wrench",
      url,
      group: "contextual",
      modes: ["default", "commands"],
      keywords: ["edit", "category", "settings", category.name],
    });
  }

  return items;
}

function buildTagActions(context) {
  const { a11y, composer, currentUser, router, siteSettings, tag } = context;
  if (!tag?.name || ["none", "all"].includes(tag.name)) {
    return [];
  }

  const additionalTags = router?.currentRoute?.attributes?.additionalTags;
  const tagNotification = router?.currentRoute?.attributes?.tagNotification;
  const items = [];

  if (
    !context.category &&
    canCreateTopic(context) &&
    (context.discovery?.topicCreator || composer)
  ) {
    items.push({
      id: `tag:new-topic:${tag.name}`,
      label: i18n("command_center.actions.new_topic_with_tag", {
        tag: tag.name,
      }),
      icon: "plus",
      shortcut: "c",
      group: "contextual",
      modes: ["default", "commands"],
      keywords: ["create", "new", "topic", "tag", tag.name],
      perform: () => performCreateTopic(context),
    });
  }

  if (currentUser && !additionalTags && tagNotification?.update) {
    items.push({
      id: `tag:notifications:${tag.name}`,
      label: i18n("command_center.actions.tag_notifications"),
      icon: "bell",
      group: "contextual",
      modes: ["default", "commands"],
      keywords: ["watch", "track", "mute", "notifications", "tag", tag.name],
      children: buildNotificationLevelChildren(
        `tag:notify:${tag.name}`,
        tagNotification.notification_level,
        async (notificationLevel) => {
          try {
            const response = await tagNotification.update({
              notification_level: notificationLevel,
            });
            const payload = response?.responseJson;
            tagNotification.set?.("notification_level", notificationLevel);
            if (payload) {
              currentUser.setProperties({
                watched_tags: payload.watched_tags,
                watching_first_post_tags: payload.watching_first_post_tags,
                tracked_tags: payload.tracked_tags,
                muted_tags: payload.muted_tags,
                regular_tags: payload.regular_tags,
              });
            }
          } catch (error) {
            popupAjaxError(error);
          }
        }
      ),
    });
  }

  if (context.site?.can_search !== false && siteSettings?.tagging_enabled) {
    items.push(
      buildScopedSearchSubMenu({
        id: `tag:search:${tag.name}`,
        label: i18n("command_center.actions.search_this_tag", {
          tag: tag.name,
        }),
        placeholder: i18n(
          "command_center.actions.search_this_tag_placeholder",
          {
            tag: tag.name,
          }
        ),
        searchQualifier: `#${tag.name}`,
        fullSearchLabelKey: "command_center.actions.search_this_tag_all",
        fullSearchLabelArgs: { tag: tag.name },
        keywords: ["search", "tag", "find", tag.name],
        context,
      })
    );
  }

  const tagUrl = sanitizeCommandUrl(buildTagUrl(tag));
  if (tagUrl) {
    items.push({
      id: `tag:copy-link:${tag.name}`,
      label: i18n("command_center.actions.copy_tag_link"),
      icon: "link",
      group: "contextual",
      modes: ["default", "commands"],
      keywords: ["copy", "url", "link", "tag", tag.name],
      perform: () => {
        clipboardCopy(window.location.origin + tagUrl);
        a11y?.announce(i18n("command_center.copied_tag_link"));
      },
    });
  }

  if (currentUser?.canEditTags && !additionalTags && tag.id != null && router) {
    items.push({
      id: `tag:edit:${tag.name}`,
      label: i18n("command_center.actions.edit_tag"),
      icon: "wrench",
      group: "contextual",
      modes: ["default", "commands"],
      keywords: ["edit", "tag", "settings", tag.name],
      perform: () =>
        router.transitionTo(
          "tag.edit.tab",
          tag.slug || tag.name,
          tag.id,
          "general"
        ),
    });
  }

  return items;
}

function buildUserActions(context) {
  const { composer, currentUser, user } = context;
  if (!user) {
    return [];
  }

  const items = [];

  if (
    currentUser?.can_send_private_messages &&
    currentUser.id !== user.id &&
    user.can_send_private_message_to_user &&
    user.username
  ) {
    items.push({
      id: `user:message:${user.username}`,
      label: i18n("command_center.actions.message_user", {
        username: user.username,
      }),
      icon: "envelope",
      group: "contextual",
      modes: ["default", "commands"],
      keywords: ["message", "pm", "dm", user.username],
      perform: () =>
        composer.open({
          action: Composer.PRIVATE_MESSAGE,
          archetypeId: "private_message",
          draftKey: composer.privateMessageDraftKey,
          draftSequence: 0,
          recipients: user.username,
        }),
    });
  }

  if (currentUser?.staff && user.adminPath) {
    items.push({
      id: `user:admin:${user.username}`,
      label: i18n("command_center.actions.manage_user"),
      icon: "wrench",
      url: user.adminPath,
      group: "contextual",
      modes: ["default", "commands"],
      keywords: ["admin", "manage", "user", user.username],
    });
  }

  return items;
}

function buildGlobalActions(context) {
  const {
    appEvents,
    composer,
    currentUser,
    interfaceColor,
    keyboardShortcuts,
    modal,
    owner,
    siteSettings,
  } = context;

  const items = [];

  if (
    canCreateTopic(context) &&
    (context.discovery?.topicCreator || composer)
  ) {
    items.push({
      id: "action:create-topic",
      label: i18n("command_center.actions.create_topic"),
      icon: "plus",
      shortcut: "c",
      group: "actions",
      modes: ["default", "commands"],
      keywords: ["compose", "create", "new", "topic", "post"],
      perform: () => performCreateTopic(context),
    });
  }

  if (currentUser?.can_send_private_messages) {
    items.push({
      id: "action:new-message",
      label: i18n("command_center.actions.new_message"),
      icon: "envelope",
      group: "actions",
      modes: ["default", "commands"],
      keywords: ["pm", "private message", "compose", "new"],
      perform: () => composer.openNewMessage({}),
    });
  }

  items.push({
    id: "action:toggle-sidebar",
    label: i18n("command_center.actions.toggle_sidebar"),
    icon: "discourse-sidebar",
    shortcut: "=",
    group: "actions",
    modes: ["default", "commands"],
    keywords: ["sidebar", "navigation", "menu", "hamburger"],
    perform: () =>
      appEvents.trigger("header:keyboard-trigger", { type: "hamburger" }),
  });

  if (
    document.querySelector("button.bulk-select") ||
    context.topic?.details?.can_move_posts
  ) {
    items.push({
      id: "action:bulk-select",
      label: i18n("command_center.actions.toggle_bulk_select"),
      icon: "list-check",
      shortcut: "shift+b",
      group: "actions",
      modes: ["default", "commands"],
      keywords: ["bulk", "select", "topics"],
      perform: () => keyboardShortcuts.toggleBulkSelect(),
    });
  }

  if (interfaceColor?.selectorAvailable) {
    const colorChildren = [
      {
        id: "action:color-light",
        label: i18n("command_center.actions.color_mode_light"),
        icon: "sun",
        active: interfaceColor.colorModeIsLight,
        perform: () => interfaceColor.forceLightMode(),
      },
      {
        id: "action:color-dark",
        label: i18n("command_center.actions.color_mode_dark"),
        icon: "moon",
        active: interfaceColor.colorModeIsDark,
        perform: () => interfaceColor.forceDarkMode(),
      },
      {
        id: "action:color-auto",
        label: i18n("command_center.actions.color_mode_auto"),
        icon: "circle-half-stroke",
        active: interfaceColor.colorModeIsAuto,
        perform: () => interfaceColor.useAutoMode(),
      },
    ];

    items.push({
      id: "action:color-mode",
      label: i18n("command_center.actions.color_mode"),
      icon: "circle-half-stroke",
      group: "actions",
      modes: ["default", "commands"],
      keywords: ["theme", "dark", "light", "auto", "appearance", "color"],
      children: colorChildren,
    });

    items.push(
      ...colorChildren.map((child) => ({
        ...child,
        group: "actions",
        modes: ["default", "commands"],
        keywords: ["theme", "appearance", "color", child.label],
      }))
    );
  }

  if (canSwitchLanguage(siteSettings, currentUser)) {
    const languageNameLookup = owner?.lookup("service:language-name-lookup");
    const locales = interfaceLanguageOptions(
      siteSettings,
      siteSettings.available_content_localization_locales,
      currentUser ? I18n.locale : undefined
    );

    if (locales.length > 1) {
      items.push({
        id: "action:switch-language",
        label: i18n("command_center.actions.switch_language"),
        icon: "globe",
        group: "actions",
        modes: ["default", "commands"],
        keywords: ["language", "locale", "translate"],
        children: locales.map((entry) => {
          const langLabel =
            languageNameLookup?.getLanguageName?.(entry.value) ||
            entry.name ||
            entry.value;
          return {
            id: `action:language:${entry.value}`,
            label: langLabel,
            icon: "globe",
            active: entry.value === I18n.locale,
            keywords: [entry.value, langLabel],
            perform: async () => {
              if (currentUser) {
                const previousLocale = currentUser.locale;
                currentUser.set("locale", entry.value);
                try {
                  await ajax(`/u/${currentUser.username}.json`, {
                    type: "PUT",
                    data: { locale: entry.value },
                  });
                } catch (error) {
                  currentUser.set("locale", previousLocale);
                  popupAjaxError(error);
                  return;
                }
              } else {
                cookie(LOCALE_COOKIE, entry.value, {
                  path: getURL("/"),
                  expires: LOCALE_COOKIE_EXPIRY,
                });
              }
              window.location.reload();
            },
          };
        }),
      });
    }
  }

  if (currentUser) {
    if (siteSettings?.enable_user_status) {
      const userStatus = owner?.lookup("service:user-status");
      items.push({
        id: "action:set-status",
        label: currentUser.status
          ? i18n("command_center.actions.edit_status")
          : i18n("command_center.actions.set_status"),
        icon: "far-face-smile",
        group: "actions",
        modes: ["default", "commands"],
        keywords: ["status", "emoji", "away", "mood"],
        perform: () =>
          modal.show(UserStatusModal, {
            model: {
              status: currentUser.status,
              pauseNotifications: currentUser.isInDoNotDisturb?.(),
              saveAction: (status, pauseNotifications) =>
                userStatus.set(status, pauseNotifications),
              deleteAction: () => userStatus.clear(),
            },
          }),
      });

      if (currentUser.status && userStatus) {
        items.push({
          id: "action:clear-status",
          label: i18n("command_center.actions.clear_status"),
          icon: "circle-xmark",
          group: "actions",
          modes: ["default", "commands"],
          keywords: ["status", "clear", "remove"],
          perform: () =>
            Promise.resolve(userStatus.clear()).catch(popupAjaxError),
        });
      }
    }

    const inDnd = Boolean(currentUser.isInDoNotDisturb?.());
    items.push({
      id: "action:do-not-disturb",
      label: inDnd
        ? i18n("command_center.actions.resume_notifications")
        : i18n("command_center.actions.pause_notifications"),
      icon: "discourse-dnd",
      group: "actions",
      modes: ["default", "commands"],
      keywords: ["dnd", "do not disturb", "pause", "mute", "notifications"],
      perform: () =>
        inDnd
          ? currentUser.leaveDoNotDisturb().catch(popupAjaxError)
          : modal.show(DoNotDisturbModal),
    });

    const presenceHidden = Boolean(currentUser.user_option?.hide_presence);
    items.push({
      id: "action:toggle-presence",
      label: presenceHidden
        ? i18n("command_center.actions.show_presence")
        : i18n("command_center.actions.hide_presence"),
      icon: presenceHidden ? "toggle-off" : "toggle-on",
      group: "actions",
      modes: ["default", "commands"],
      keywords: ["presence", "online", "offline", "status", "hide"],
      perform: async () => {
        currentUser.set("user_option.hide_presence", !presenceHidden);
        try {
          await currentUser.save(["hide_presence"]);
        } catch (error) {
          currentUser.set("user_option.hide_presence", presenceHidden);
          popupAjaxError(error);
        }
      },
    });

    if (
      currentUser.all_unread_notifications_count > 0 ||
      currentUser.unread_high_priority_notifications > 0
    ) {
      items.push({
        id: "action:mark-notifications-read",
        label: i18n("command_center.actions.mark_notifications_read"),
        icon: "check",
        group: "actions",
        modes: ["default", "commands"],
        keywords: ["notifications", "read", "clear", "dismiss"],
        perform: async () => {
          try {
            await ajax("/notifications/mark-read", { type: "PUT" });
            currentUser.set("all_unread_notifications_count", 0);
            currentUser.set("unread_high_priority_notifications", 0);
            currentUser.set("grouped_unread_notifications", {});
          } catch (error) {
            popupAjaxError(error);
          }
        },
      });
    }

    if (currentUser.can_post_anonymously || currentUser.is_anonymous) {
      items.push({
        id: "action:toggle-anonymous",
        label: currentUser.is_anonymous
          ? i18n("command_center.actions.switch_from_anon")
          : i18n("command_center.actions.switch_to_anon"),
        icon: currentUser.is_anonymous ? "ban" : "user-secret",
        group: "actions",
        modes: ["default", "commands"],
        keywords: ["anonymous", "anon", "incognito", "switch"],
        perform: async () => {
          try {
            await ajax(userPath("toggle-anon"), { type: "POST" });
          } catch (error) {
            popupAjaxError(error);
            return;
          }
          window.location.reload();
        },
      });
    }
  }

  items.push({
    id: "action:keyboard-shortcuts",
    label: i18n("command_center.actions.keyboard_shortcuts"),
    icon: "keyboard",
    shortcut: "?",
    group: "actions",
    modes: ["default", "commands"],
    keywords: ["help", "hotkeys", "shortcuts"],
    perform: () => modal.show(KeyboardShortcutsHelp),
  });

  if (currentUser) {
    items.push({
      id: "action:logout",
      label: i18n("command_center.actions.log_out"),
      icon: "right-from-bracket",
      shortcut: "shift+z shift+z",
      group: "actions",
      modes: ["default", "commands"],
      keywords: ["logout", "sign out"],
      perform: () => owner.lookup("route:application").send("logout"),
    });
  }

  return items;
}

function formatPopupShortcut(shortcut) {
  if (!shortcut) {
    return undefined;
  }

  return `mod+${shortcut.toLowerCase()}`;
}

function buildPopupMenuItem(option, { composer, resolveToolbarEvent }) {
  if (!option?.condition) {
    return null;
  }

  const optionId =
    option.name ||
    option.label ||
    option.translatedLabel ||
    option.title ||
    option.translatedTitle;
  const label =
    option.translatedLabel ||
    (option.label ? i18n(option.label) : null) ||
    option.translatedTitle ||
    (option.title ? i18n(option.title) : option.name);
  if (!optionId || !label) {
    return null;
  }

  const resolvedIcon =
    typeof option.icon === "function"
      ? option.icon({ state: resolveToolbarEvent()?.state || {} })
      : option.icon;

  if (Array.isArray(option.submenu)) {
    const children = option.submenu
      .map((child) =>
        buildPopupMenuItem(child, { composer, resolveToolbarEvent })
      )
      .filter(Boolean);

    if (children.length === 0) {
      return null;
    }

    return {
      id: `composer:popup:${optionId}`,
      label,
      icon: resolvedIcon || "plus",
      group: "composer",
      modes: ["default", "commands"],
      keywords: ["composer", option.name, label].filter(Boolean),
      children,
    };
  }

  if (!option.action) {
    return null;
  }

  return {
    id: `composer:popup:${optionId}`,
    label,
    icon: resolvedIcon || "plus",
    shortcut: formatPopupShortcut(option.shortcut),
    active:
      typeof option.active === "function"
        ? Boolean(option.active({ state: resolveToolbarEvent()?.state || {} }))
        : undefined,
    group: "composer",
    modes: ["default", "commands"],
    keywords: ["composer", option.name, label].filter(Boolean),
    perform: () => {
      const event = resolveToolbarEvent();
      if (!event) {
        return;
      }
      composer.storeToolbarState(event);
      return composer.onPopupMenuAction(option, event);
    },
  };
}

function buildComposerActions(context) {
  const { composer, currentUser, modal, site } = context;
  const model = composer?.model;
  if (!model) {
    return [];
  }

  const isOpen = Boolean(model.viewOpenOrFullscreen);
  const isMinimized =
    !isOpen && (Boolean(model.viewDraft) || model.composeState === "draft");

  if (!isOpen && !isMinimized) {
    return [];
  }

  const items = [];

  const addDiscardItem = () => {
    const isEditing = Boolean(model.editingPost);
    items.push({
      id: "composer:discard",
      label: i18n(
        isEditing
          ? "command_center.actions.discard_edit"
          : "command_center.actions.discard_draft"
      ),
      icon: "trash-can",
      group: "composer",
      modes: ["default", "commands"],
      keywords: [
        "composer",
        "discard",
        "cancel",
        "abandon",
        "delete",
        "close",
        "draft",
        ...(isEditing ? ["edit", "changes"] : []),
      ],
      perform: () =>
        composer.cancelComposer
          ? composer.cancelComposer()
          : composer.cancel?.(),
    });
  };

  const addSaveAndCloseItem = () => {
    if (
      model.anyDirty &&
      (typeof composer.saveAndCloseComposer === "function" ||
        typeof composer.saveAndClose === "function")
    ) {
      items.push({
        id: "composer:save-and-close",
        label: i18n("command_center.actions.save_and_close_composer"),
        icon: "xmark",
        group: "composer",
        modes: ["default", "commands"],
        keywords: ["composer", "save", "close", "draft", "later"],
        perform: () =>
          composer.saveAndCloseComposer
            ? composer.saveAndCloseComposer()
            : composer.saveAndClose?.(),
      });
    }
  };

  const addFullscreenItem = () => {
    if (site?.mobileView || composer.disableTextarea) {
      return;
    }

    const isFullscreen = isOpen && Boolean(model.viewFullscreen);
    items.push({
      id: "composer:toggle-fullscreen",
      label: i18n(
        isFullscreen
          ? "command_center.actions.exit_fullscreen"
          : "command_center.actions.enter_fullscreen"
      ),
      icon: isFullscreen ? "discourse-compress" : "discourse-expand",
      shortcut: "shift+f11",
      group: "composer",
      modes: ["default", "commands"],
      keywords: [
        "composer",
        "fullscreen",
        "toggle",
        "expand",
        "collapse",
        "maximize",
        "exit",
        ...(isMinimized ? ["draft", "open", "resume"] : []),
      ],
      perform: () => {
        if (isMinimized) {
          composer.unshrink?.();
        }
        composer.toggleFullscreen?.();
        if (isMinimized) {
          return composer.focusComposer?.();
        }
      },
    });
  };

  if (isMinimized) {
    items.push({
      id: "composer:resume-draft",
      label: i18n("command_center.actions.resume_draft"),
      icon: "pencil",
      shortcut: "shift+c",
      group: "composer",
      modes: ["default", "commands"],
      keywords: [
        "composer",
        "draft",
        "resume",
        "open",
        "expand",
        "unminimize",
        "edit",
      ],
      perform: () => {
        composer.unshrink?.();
        return composer.focusComposer?.();
      },
    });

    addFullscreenItem();
    addSaveAndCloseItem();
    addDiscardItem();

    return items;
  }

  const resolveToolbarEvent = () =>
    context.composerToolbarEvent || composer.createToolbarEvent?.() || null;
  const hasEditor = Boolean(resolveToolbarEvent());

  if (hasEditor && currentUser && currentUser.link_posting_access !== "none") {
    items.push({
      id: "composer:insert-link",
      label: i18n("command_center.actions.insert_link"),
      icon: "link",
      shortcut: "mod+k",
      group: "composer",
      modes: ["default", "commands"],
      keywords: [
        "composer",
        "link",
        "url",
        "hyperlink",
        "insert",
        "add",
        "topic",
      ],
      perform: () => {
        const event = resolveToolbarEvent();
        if (!event) {
          return;
        }
        return modal.show(UpsertHyperlink, {
          model: {
            hasSelection: Boolean(
              event.selected && event.selected.start !== event.selected.end
            ),
            toolbarEvent: event,
          },
        });
      },
    });
  }

  if (hasEditor) {
    for (const option of composer.popupMenuOptions || []) {
      const item = buildPopupMenuItem(option, {
        composer,
        resolveToolbarEvent,
      });
      if (item) {
        items.push(item);
      }
    }
  }

  items.push({
    id: "composer:minimize",
    label: i18n("command_center.actions.minimize_composer"),
    icon: "minus",
    group: "composer",
    modes: ["default", "commands"],
    keywords: ["composer", "minimize", "collapse", "shrink", "hide", "draft"],
    perform: () =>
      composer.shrink ? composer.shrink() : composer.collapse?.(),
  });

  addDiscardItem();
  addSaveAndCloseItem();

  if (composer.allowPreview) {
    const previewLabelKey =
      composer.showPreview === true
        ? "command_center.actions.hide_preview"
        : composer.showPreview === false
          ? "command_center.actions.show_preview"
          : "command_center.actions.toggle_preview";

    items.push({
      id: "composer:toggle-preview",
      label: i18n(previewLabelKey),
      icon: "desktop",
      group: "composer",
      modes: ["default", "commands"],
      keywords: ["composer", "preview", "toggle", "hide", "show"],
      perform: () => composer.togglePreview?.(),
    });
  }

  addFullscreenItem();

  if (
    hasEditor &&
    composer.allowUpload &&
    document.getElementById("file-uploader")
  ) {
    items.push({
      id: "composer:upload-file",
      label: i18n("command_center.actions.upload_file"),
      icon: "upload",
      group: "composer",
      modes: ["default", "commands"],
      keywords: ["composer", "upload", "file", "image", "attach"],
      perform: () => document.getElementById("file-uploader")?.click(),
    });
  }

  return items;
}

export const actionsProvider = {
  id: "core-actions",
  modes: ["default", "commands"],
  priority: 5,

  getItems(_query, context) {
    return [
      ...buildComposerActions(context),
      ...buildTopicActions(context),
      ...buildCategoryActions(context),
      ...buildTagActions(context),
      ...buildUserActions(context),
      ...buildGlobalActions(context),
    ];
  },
};
