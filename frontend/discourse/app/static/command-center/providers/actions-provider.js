import KeyboardShortcutsHelp from "discourse/components/modal/keyboard-shortcuts-help";
import UpsertHyperlink from "discourse/components/modal/upsert-hyperlink";
import getURL from "discourse/lib/get-url";
import { applyValueTransformer } from "discourse/lib/transformer";
import { clipboardCopy } from "discourse/lib/utilities";
import Category from "discourse/models/category";
import Composer from "discourse/models/composer";
import { i18n } from "discourse-i18n";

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

function buildTopicActions(context) {
  const { a11y, currentUser, owner, router, topic } = context;
  if (!topic) {
    return [];
  }

  const topicController = owner.lookup("controller:topic");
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
          active: currentLevel === 3,
          perform: () => details.updateNotifications(3),
        },
        {
          id: "topic:notify-tracking",
          label: i18n("command_center.actions.tracking_tracking"),
          icon: "bell",
          shortcut: "m t",
          active: currentLevel === 2,
          perform: () => details.updateNotifications(2),
        },
        {
          id: "topic:notify-regular",
          label: i18n("command_center.actions.tracking_regular"),
          icon: "far-bell",
          shortcut: "m r",
          active: currentLevel === 1,
          perform: () => details.updateNotifications(1),
        },
        {
          id: "topic:notify-muted",
          label: i18n("command_center.actions.tracking_muted"),
          icon: "discourse-bell-slash",
          shortcut: "m m",
          active: currentLevel === 0,
          perform: () => details.updateNotifications(0),
        },
      ],
    });
  }

  if (topicController) {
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

  items.push({
    id: "topic:search-in-topic",
    label: i18n("command_center.actions.search_this_topic"),
    icon: "magnifying-glass",
    url: getURL(`/search?q=${encodeURIComponent(`topic:${topic.id}`)}`),
    group: "contextual",
    modes: ["default", "commands"],
    keywords: ["search", "topic", "find"],
    perform: () =>
      router.transitionTo("full-page-search", {
        queryParams: { q: `topic:${topic.id}` },
      }),
  });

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
        perform: () => topicController.send("showFeatureTopic"),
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

function buildCategoryActions(context) {
  const { category, composer } = context;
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

  if (context.currentUser?.admin || category.can_edit) {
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

const EXPLICIT_MODIFIER_PREFIX =
  /^(mod|meta|command|cmd|ctrl|control|alt|option)\+/i;

function formatPopupShortcut(shortcut) {
  if (!shortcut) {
    return undefined;
  }

  const normalized = shortcut.toLowerCase();
  return EXPLICIT_MODIFIER_PREFIX.test(normalized)
    ? normalized
    : `mod+${normalized}`;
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
  const { composer, currentUser, modal } = context;
  if (!composer?.model?.viewOpenOrFullscreen) {
    return [];
  }

  const resolveToolbarEvent = () =>
    context.composerToolbarEvent || composer.createToolbarEvent?.() || null;

  const items = [];

  if (
    resolveToolbarEvent() &&
    currentUser &&
    currentUser.link_posting_access !== "none"
  ) {
    items.push({
      id: "composer:insert-link",
      label: i18n("command_center.actions.insert_link"),
      icon: "link",
      shortcut: "mod+l",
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

  for (const option of composer.popupMenuOptions || []) {
    const item = buildPopupMenuItem(option, {
      composer,
      resolveToolbarEvent,
    });
    if (item) {
      items.push(item);
    }
  }

  if (composer.allowPreview) {
    items.push({
      id: "composer:toggle-preview",
      label: i18n("command_center.actions.toggle_preview"),
      icon: "desktop",
      group: "composer",
      modes: ["default", "commands"],
      keywords: ["composer", "preview", "hide", "show"],
      perform: () => composer.togglePreview(),
    });
  }

  items.push({
    id: "composer:toggle-fullscreen",
    label: i18n("command_center.actions.toggle_fullscreen"),
    icon: "up-right-and-down-left-from-center",
    shortcut: "shift+f11",
    group: "composer",
    modes: ["default", "commands"],
    keywords: ["composer", "fullscreen", "expand", "collapse"],
    perform: () => composer.toggleFullscreen(),
  });

  if (composer.allowUpload && document.getElementById("file-uploader")) {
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
      ...buildUserActions(context),
      ...buildGlobalActions(context),
    ];
  },
};
