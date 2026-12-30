import { getCommandCenterUserLinks } from "discourse/lib/command-center/registry";
import getURL from "discourse/lib/get-url";
import { i18n } from "discourse-i18n";

const PROFILE_LINKS = [
  {
    name: "admin",
    href: ({ currentUser }) => currentUser.adminPath,
    label: "admin.user.manage_user",
    icon: "wrench",
    displayed: ({ currentUser }) => currentUser.staff,
  },
  {
    name: "summary",
    route: "user.summary",
    label: "user.summary.title",
    icon: "user",
    displayed: ({ currentUser }) => !currentUser.profile_hidden,
  },
  {
    name: "badges",
    route: "user.badges",
    label: "badges.title",
    icon: "certificate",
    displayed: ({ owner, siteSettings }) => {
      const controller = owner.lookup("controller:user");
      return controller?.viewingSelf
        ? controller.showBadges
        : siteSettings.enable_badges;
    },
  },
];

const ACTIVITY_LINKS = [
  {
    name: "activity-all",
    route: "userActivity.index",
    label: "user.filters.all",
    icon: "bars-staggered",
    shortcut: "g p",
  },
  {
    name: "activity-topics",
    route: "userActivity.topics",
    label: "user_action_groups.4",
    icon: "list-ul",
  },
  {
    name: "activity-replies",
    route: "userActivity.replies",
    label: "user_action_groups.5",
    icon: "reply",
  },
  {
    name: "activity-read",
    route: "userActivity.read",
    label: "user.read",
    icon: "clock-rotate-left",
  },
  {
    name: "activity-drafts",
    route: "userActivity.drafts",
    label: "drafts.label",
    icon: "pencil",
    shortcut: "g d",
    badgeCount: ({ currentUser }) =>
      currentUser?.draft_count > 0 ? currentUser.draft_count : undefined,
  },
  {
    name: "activity-pending",
    route: "userActivity.pending",
    icon: "clock",
    displayed: ({ currentUser }) => currentUser.pending_posts_count > 0,
    text: ({ currentUser }) =>
      i18n("pending_posts.label_with_count", {
        count: currentUser.pending_posts_count,
      }),
  },
  {
    name: "activity-likes",
    route: "userActivity.likesGiven",
    label: "user_action_groups.1",
    icon: "heart",
  },
  {
    name: "activity-bookmarks",
    route: "userActivity.bookmarks",
    label: "user_action_groups.3",
    icon: "bookmark",
    shortcut: "g b",
  },
];

const NOTIFICATION_LINKS = [
  {
    name: "notifications-all",
    route: "userNotifications.index",
    label: "user.filters.all",
    icon: "bell",
  },
  {
    name: "notifications-responses",
    route: "userNotifications.responses",
    label: "user_action_groups.5",
    icon: "reply",
  },
  {
    name: "notifications-likes",
    route: "userNotifications.likesReceived",
    label: "user_action_groups.2",
    icon: "heart",
  },
  {
    name: "notifications-mentions",
    route: "userNotifications.mentions",
    label: "user_action_groups.7",
    icon: "at",
    displayed: ({ siteSettings }) => siteSettings.enable_mentions,
  },
  {
    name: "notifications-edits",
    route: "userNotifications.edits",
    label: "user_action_groups.11",
    icon: "pencil",
  },
  {
    name: "notifications-links",
    route: "userNotifications.links",
    label: "user_action_groups.17",
    icon: "link",
  },
];

const INVITE_LINKS = [
  {
    name: "invites-pending",
    route: "userInvited.show",
    routeParams: ["pending"],
    label: "user.invited.pending_tab",
    icon: "hourglass-start",
  },
  {
    name: "invites-expired",
    route: "userInvited.show",
    routeParams: ["expired"],
    label: "user.invited.expired_tab",
    icon: "circle-xmark",
  },
  {
    name: "invites-redeemed",
    route: "userInvited.show",
    routeParams: ["redeemed"],
    label: "user.invited.redeemed_tab",
    icon: "check",
  },
];

const PREFERENCES_LINKS = [
  {
    name: "preferences-account",
    route: "preferences.account",
    label: "user.preferences_nav.account",
    icon: "circle-user",
  },
  {
    name: "preferences-security",
    route: "preferences.security",
    label: "user.preferences_nav.security",
    icon: "lock",
  },
  {
    name: "preferences-profile",
    route: "preferences.profile",
    label: "user.preferences_nav.profile",
    icon: "address-card",
  },
  {
    name: "preferences-emails",
    route: "preferences.emails",
    label: "user.preferences_nav.emails",
    icon: "envelope",
  },
  {
    name: "preferences-notifications",
    route: "preferences.notifications",
    label: "user.preferences_nav.notifications",
    icon: "bell",
  },
  {
    name: "preferences-tracking",
    route: "preferences.tracking",
    label: "user.preferences_nav.tracking",
    icon: "plus",
    displayed: ({ currentUser }) =>
      currentUser.can_change_tracking_preferences !== false,
  },
  {
    name: "preferences-users",
    route: "preferences.users",
    label: "user.preferences_nav.users",
    icon: "users",
  },
  {
    name: "preferences-interface",
    route: "preferences.interface",
    label: "user.preferences_nav.interface",
    icon: "desktop",
  },
  {
    name: "preferences-navigation-menu",
    route: "preferences.navigation-menu",
    label: "user.preferences_nav.navigation_menu",
    icon: "bars",
  },
  {
    name: "preferences-calendar-subscriptions",
    route: "preferences.calendar-subscriptions",
    label: "user.preferences_nav.calendar_subscriptions",
    icon: "calendar-days",
  },
];

function messageLinks({ owner }) {
  const messages = owner.lookup("controller:user-private-messages");
  const group = messages?.isGroup && messages?.group?.name;
  const viewingSelf = () => messages?.viewingSelf ?? true;

  if (group) {
    return [
      {
        name: "messages-group-latest",
        route: "userPrivateMessages.group.index",
        routeParams: [group],
        label: "categories.latest",
        icon: "envelope",
      },
      {
        name: "messages-group-new",
        displayed: viewingSelf,
        route: "userPrivateMessages.group.new",
        routeParams: [group],
        label: "user.messages.new",
        icon: "circle-exclamation",
      },
      {
        name: "messages-group-unread",
        displayed: viewingSelf,
        route: "userPrivateMessages.group.unread",
        routeParams: [group],
        label: "user.messages.unread",
        icon: "circle-plus",
      },
      {
        name: "messages-group-archive",
        displayed: viewingSelf,
        route: "userPrivateMessages.group.archive",
        routeParams: [group],
        label: "user.messages.archive",
        icon: "box-archive",
      },
    ];
  }

  return [
    {
      name: "messages-latest",
      route: "userPrivateMessages.user.index",
      label: "categories.latest",
      icon: "envelope",
      shortcut: "g m",
    },
    {
      name: "messages-sent",
      route: "userPrivateMessages.user.sent",
      label: "user.messages.sent",
      icon: "reply",
    },
    {
      name: "messages-new",
      displayed: viewingSelf,
      route: "userPrivateMessages.user.new",
      label: "user.messages.new",
      icon: "circle-exclamation",
    },
    {
      name: "messages-unread",
      displayed: viewingSelf,
      route: "userPrivateMessages.user.unread",
      label: "user.messages.unread",
      icon: "circle-plus",
    },
    {
      name: "messages-archive",
      route: "userPrivateMessages.user.archive",
      label: "user.messages.archive",
      icon: "box-archive",
    },
  ];
}

const SECTIONS = [
  { name: "profile", links: PROFILE_LINKS },
  {
    name: "activity",
    title: "user.activity_stream",
    displayed: ({ currentUser }) => !currentUser.profile_hidden,
    links: ACTIVITY_LINKS,
  },
  {
    name: "notifications",
    title: "user.notifications",
    links: NOTIFICATION_LINKS,
  },
  {
    name: "messages",
    title: "user.private_messages",
    displayed: ({ currentUser }) => currentUser.can_send_private_messages,
    links: messageLinks,
  },
  {
    name: "invites",
    title: "user.invited.title",
    displayed: ({ currentUser }) =>
      currentUser.can_invite_to_forum && !currentUser.profile_hidden,
    links: INVITE_LINKS,
  },
  {
    name: "preferences",
    title: "user.preferences.title",
    displayed: ({ currentUser }) => currentUser.can_edit !== false,
    links: PREFERENCES_LINKS,
  },
];

function userItemForLink(link, sectionName, title, context) {
  if (link.displayed && !link.displayed(context)) {
    return;
  }

  const href = typeof link.href === "function" ? link.href(context) : link.href;
  const url = href
    ? getURL(href)
    : context.router.urlFor(
        link.route,
        context.currentUser.username,
        ...(link.routeParams ?? [])
      );

  if (!url) {
    return;
  }

  const text =
    typeof link.text === "function"
      ? link.text(context)
      : link.text || i18n(link.label);
  const badgeCount =
    typeof link.badgeCount === "function"
      ? link.badgeCount(context)
      : link.badgeCount;
  return {
    id: `user-nav:${sectionName}:${link.name}`,
    label: title ? `${title} › ${text}` : text,
    subtitle: title || i18n("command_center.groups.user"),
    icon: link.icon || "user",
    ...(link.shortcut ? { shortcut: link.shortcut } : {}),
    ...(badgeCount ? { badgeCount } : {}),
    url,
    group: "user",
    modes: ["default"],
    keywords: [text, title, link.name.replaceAll("-", " ")]
      .filter(Boolean)
      .join(" "),
  };
}

export function collectUserItems(context) {
  if (!context.currentUser?.username) {
    return [];
  }

  const items = [];
  for (const section of SECTIONS) {
    if (section.displayed && !section.displayed(context)) {
      continue;
    }

    const title = section.title && i18n(section.title);
    const links =
      typeof section.links === "function"
        ? section.links(context)
        : section.links;

    for (const link of [...links, ...getCommandCenterUserLinks(section.name)]) {
      try {
        const item = userItemForLink(link, section.name, title, context);
        if (item) {
          items.push(item);
        }
      } catch {
        // A plugin callback or unavailable route must not drop the entire navigation provider.
      }
    }
  }

  return items;
}
