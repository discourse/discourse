import adminUserPath from "discourse/lib/admin-user-path";
import { ajax } from "discourse/lib/ajax";
import { avatarUrl } from "discourse/lib/avatar-utils";
import getURL from "discourse/lib/get-url";
import { isValidSearchTerm, searchForTerm } from "discourse/lib/search";
import PMTagSectionLink from "discourse/lib/sidebar/user/tags-section/pm-tag-section-link";
import { applyValueTransformer } from "discourse/lib/transformer";
import { skipSearch } from "discourse/lib/user-search";
import { scoreCommandItem } from "discourse/static/command-center/fuzzy-match";
import {
  buildTagUrl,
  sanitizeCommandUrl,
} from "discourse/static/command-center/url-utils";
import { i18n } from "discourse-i18n";

const MAX_TAG_RESULTS = 6;

const GROUP_ALIAS_LEVELS = {
  NOBODY: 0,
  ONLY_ADMINS: 1,
  MODS_AND_ADMINS: 2,
  MEMBERS_MODS_AND_ADMINS: 3,
  OWNERS_MODS_AND_ADMINS: 4,
  EVERYONE: 99,
};

function canMessageGroup(group, currentUser) {
  if (!currentUser) {
    return false;
  }

  if (typeof group.messageable === "boolean") {
    return group.messageable;
  }

  if (currentUser.silenced) {
    return false;
  }

  switch (group.messageable_level) {
    case GROUP_ALIAS_LEVELS.EVERYONE:
      return true;
    case GROUP_ALIAS_LEVELS.ONLY_ADMINS:
      return Boolean(currentUser.admin);
    case GROUP_ALIAS_LEVELS.MODS_AND_ADMINS:
      return Boolean(currentUser.staff);
    case GROUP_ALIAS_LEVELS.MEMBERS_MODS_AND_ADMINS:
      return Boolean(currentUser.staff || group.is_group_user);
    case GROUP_ALIAS_LEVELS.OWNERS_MODS_AND_ADMINS:
      return Boolean(currentUser.staff || group.is_group_owner);
    default:
      return false;
  }
}

function buildUserActions(user, context) {
  const { composer, currentUser } = context || {};
  const url = getURL(`/u/${encodeURIComponent(user.username)}`);
  const actions = [
    {
      id: `user:profile:${user.username}`,
      label: i18n("command_center.actions.go_to_profile"),
      icon: "user",
      url,
      keywords: ["profile", "user", user.username, user.name].filter(Boolean),
    },
  ];

  if (
    currentUser?.can_send_private_messages &&
    composer &&
    currentUser.username?.toLowerCase() !== user.username.toLowerCase()
  ) {
    actions.push({
      id: `user:message:${user.username}`,
      label: i18n("command_center.actions.message_user", {
        username: user.username,
      }),
      icon: "envelope",
      keywords: [
        "message",
        "pm",
        "private message",
        user.username,
        user.name,
      ].filter(Boolean),
      perform: () => composer.openNewMessage({ recipients: user.username }),
    });
  }

  if (currentUser?.staff && user.id != null) {
    actions.push({
      id: `user:admin:${user.username}`,
      label: i18n("command_center.actions.manage_user"),
      icon: "wrench",
      url: getURL(
        adminUserPath(user.id, encodeURIComponent(user.username.toLowerCase()))
      ),
      keywords: ["admin", "manage", "user", user.username].filter(Boolean),
    });
  }

  return applyValueTransformer("command-center-entity-actions", actions, {
    type: "user",
    entity: user,
    context,
  });
}

function buildGroupActions(group, context) {
  const { composer, currentUser } = context || {};
  const name = group.name;
  const displayName = group.fullName || group.full_name || name;
  const url = group.url || getURL(`/g/${encodeURIComponent(name)}`);
  const actions = [
    {
      id: `group:view:${name}`,
      label: i18n("command_center.actions.go_to_group"),
      icon: "users",
      url,
      keywords: ["group", "view", name, displayName].filter(Boolean),
    },
  ];

  if (composer && canMessageGroup(group, currentUser)) {
    actions.push({
      id: `group:message:${name}`,
      label: i18n("command_center.actions.message_group", {
        group: displayName,
      }),
      icon: "envelope",
      keywords: ["message", "pm", "private message", name, displayName].filter(
        Boolean
      ),
      perform: () =>
        composer.openNewMessage({ recipients: name, hasGroups: true }),
    });
  }

  if (currentUser?.admin) {
    actions.push({
      id: `group:manage:${name}`,
      label: i18n("command_center.actions.manage_group"),
      icon: "wrench",
      url: getURL(`/g/${encodeURIComponent(name)}/manage`),
      keywords: ["admin", "manage", "group", name, displayName].filter(Boolean),
    });
  }

  return applyValueTransformer("command-center-entity-actions", actions, {
    type: "group",
    entity: { id: group.id, name, fullName: displayName },
    context,
  });
}

function buildUserItem(user, context, modes) {
  const imageUrl = avatarUrl(user.avatar_template, "tiny");
  const children = buildUserActions(user, context);
  const hasMultipleActions = Array.isArray(children) && children.length > 1;
  const url = getURL(`/u/${encodeURIComponent(user.username)}`);

  return {
    id: `user:${user.username}`,
    label: user.username,
    subtitle: user.name || i18n("command_center.subtitles.user"),
    icon: "user",
    ...(imageUrl ? { prefixType: "image", prefixValue: imageUrl } : {}),
    group: "users",
    modes,
    keywords: [user.username, user.name].filter(Boolean),
    ...(hasMultipleActions ? { children } : { url }),
  };
}

function buildGroupItem(group, context, modes) {
  const displayName = group.full_name || group.fullName || group.name;
  const children = buildGroupActions(group, context);
  const hasMultipleActions = Array.isArray(children) && children.length > 1;
  const url = group.url || getURL(`/g/${encodeURIComponent(group.name)}`);

  return {
    id: `group:${group.name}`,
    label: displayName,
    subtitle: i18n("command_center.subtitles.group"),
    icon: "users",
    group: "groups",
    modes,
    keywords: [group.name, displayName].filter(Boolean),
    ...(hasMultipleActions ? { children } : { url }),
  };
}

function rankCandidates(items, term) {
  if (!term || items.length < 2) {
    return items;
  }

  return items
    .map((item, index) => ({
      item,
      index,
      score: scoreCommandItem(item, term)?.score || 0,
    }))
    .sort((a, b) => b.score - a.score || a.index - b.index)
    .map((entry) => entry.item);
}

function resolvePmTagUrl(tag, currentUser, router) {
  if (!currentUser || !router) {
    return null;
  }

  const link = new PMTagSectionLink({ tag, currentUser });
  try {
    return sanitizeCommandUrl(router.urlFor(link.route, ...link.models));
  } catch {
    return null;
  }
}

function mapUsersAndGroups(result, context, term = "") {
  if (!result) {
    return [];
  }

  const users = [];
  for (const user of result.users || []) {
    if (user?.username) {
      users.push(buildUserItem(user, context, ["default", "users"]));
    }
  }

  const groups = [];
  for (const group of result.groups || []) {
    if (group?.name) {
      groups.push(buildGroupItem(group, context, ["default", "users"]));
    }
  }

  return [
    ...rankCandidates(users, term).slice(0, 8),
    ...rankCandidates(groups, term).slice(0, 5),
  ];
}

export async function awaitAbortable(promise, signal) {
  if (!signal) {
    return await promise;
  }

  if (signal.aborted) {
    promise.abort?.();
    return null;
  }

  const abortHandler = () => promise.abort?.();
  signal.addEventListener("abort", abortHandler, { once: true });

  try {
    return await promise;
  } finally {
    signal.removeEventListener("abort", abortHandler);
  }
}

function parseSearchQuery(query) {
  const trimmed = query?.trim() || "";
  return {
    trimmed,
    isTagPrefix: trimmed.startsWith("#"),
    isUserPrefix: trimmed.startsWith("@"),
    isCommandPrefix: trimmed.startsWith(">"),
    cleanTerm: trimmed.replace(/^[#@>]\s*/, ""),
  };
}

async function fetchMatchingTags(term, context, signal) {
  const { currentUser, router, sessionCache, siteSettings } = context || {};
  if (!siteSettings?.tagging_enabled || !term) {
    return [];
  }

  const configuredMax = Number(siteSettings.max_tag_search_results);
  const limit =
    Number.isFinite(configuredMax) && configuredMax > 0
      ? Math.min(MAX_TAG_RESULTS, Math.floor(configuredMax))
      : undefined;
  const cacheKey = `tags:${limit ?? "default"}:${term.toLowerCase()}`;

  try {
    let rawResults = sessionCache?.get(cacheKey);
    if (!rawResults) {
      const response = await awaitAbortable(
        ajax("/tags/filter/search", {
          data: limit ? { limit, q: term } : { q: term },
        }),
        signal
      );
      if (signal?.aborted || !response) {
        return [];
      }
      rawResults = response.results || [];
      sessionCache?.set(cacheKey, rawResults);
    }

    const pmTagsById = new Map();
    const pmTagsByName = new Map();
    for (const rawTag of currentUser?.sidebarTags || []) {
      if (typeof rawTag !== "object" || rawTag === null || !rawTag.pm_only) {
        continue;
      }

      if (rawTag.id != null) {
        pmTagsById.set(String(rawTag.id), rawTag);
      }
      if (rawTag.name) {
        pmTagsByName.set(rawTag.name.toLowerCase(), rawTag);
      }
    }

    const items = [];
    for (const entry of rawResults) {
      if (!entry || entry.model) {
        continue;
      }

      const rawName = entry.name || entry.text;
      if (!rawName) {
        continue;
      }

      const name = rawName.endsWith("::tag") ? rawName.slice(0, -5) : rawName;
      const slug = entry.slug || name;
      const savedPmTag =
        (entry.id != null ? pmTagsById.get(String(entry.id)) : null) ||
        pmTagsByName.get(name.toLowerCase());
      const pmTag =
        savedPmTag || (entry.pm_only ? { id: entry.id, name, slug } : null);
      const url = pmTag
        ? resolvePmTagUrl(pmTag, currentUser, router)
        : buildTagUrl({ id: entry.id, name, slug: entry.slug });
      if (!url) {
        continue;
      }

      items.push({
        id: `tag:${name}`,
        label: name,
        subtitle: i18n("command_center.subtitles.tag"),
        icon: "tag",
        url,
        group: "tags",
        modes: ["default", "entities"],
        keywords: [name, slug, "tag"].filter(Boolean),
      });
    }

    return rankCandidates(items, term).slice(0, limit || MAX_TAG_RESULTS);
  } catch {
    return [];
  }
}

async function fetchMatchingUsersAndGroups(term, context, signal) {
  if (!term || skipSearch(term, false, false)) {
    return [];
  }

  const sessionCache = context?.sessionCache;
  const cacheKey = `users:${term.toLowerCase()}`;

  try {
    let result = sessionCache?.get(cacheKey);
    if (!result) {
      result = await awaitAbortable(
        ajax("/u/search/users", {
          data: {
            term,
            include_groups: true,
            include_messageable_groups: true,
            limit: 8,
          },
        }),
        signal
      );
      if (signal?.aborted || !result) {
        return [];
      }
      sessionCache?.set(cacheKey, result);
    }

    return mapUsersAndGroups(result, context, term);
  } catch {
    return [];
  }
}

async function fetchFullTextResults(
  term,
  context,
  signal,
  { excludeTopics = false } = {}
) {
  const { sessionCache, site, siteSettings } = context || {};
  if (
    site?.can_search === false ||
    !siteSettings ||
    !isValidSearchTerm(term, siteSettings)
  ) {
    return [];
  }

  const cacheKey = excludeTopics
    ? `search:exclude_topics:${term.toLowerCase()}`
    : null;

  try {
    let results = cacheKey ? sessionCache?.get(cacheKey) : null;
    if (!results) {
      results = await awaitAbortable(
        searchForTerm(
          term,
          excludeTopics ? { typeFilter: "exclude_topics" } : undefined
        ),
        signal
      );
      if (signal?.aborted || !results) {
        return [];
      }
      if (cacheKey) {
        sessionCache?.set(cacheKey, results);
      }
    }

    if (excludeTopics) {
      const items = [];

      if (siteSettings?.tagging_enabled) {
        for (const tag of (results.tags || []).slice(0, MAX_TAG_RESULTS)) {
          if (!tag?.name) {
            continue;
          }
          const url =
            sanitizeCommandUrl(tag.url) ||
            buildTagUrl({ id: tag.id, name: tag.name, slug: tag.slug });
          if (!url) {
            continue;
          }

          items.push({
            id: `tag:${tag.name}`,
            label: tag.name,
            subtitle: i18n("command_center.subtitles.tag"),
            icon: "tag",
            url,
            group: "tags",
            modes: ["default", "entities"],
            keywords: [tag.name, tag.slug, "tag"].filter(Boolean),
          });
        }
      }

      for (const user of (results.users || []).slice(0, 5)) {
        if (user?.username) {
          items.push(buildUserItem(user, context, ["default", "users"]));
        }
      }

      for (const group of (results.groups || []).slice(0, 3)) {
        if (group?.name) {
          items.push(buildGroupItem(group, context, ["default", "users"]));
        }
      }

      return items;
    }

    const items = [];
    const seenTopicIds = new Set();

    const addTopic = (topic) => {
      if (!topic || seenTopicIds.has(topic.id) || items.length >= 5) {
        return;
      }
      seenTopicIds.add(topic.id);

      items.push({
        id: `topic:${topic.id}`,
        label: topic.title || topic.fancyTitle,
        icon: "layer-group",
        url: topic.url || getURL(`/t/${topic.slug}/${topic.id}`),
        group: "topics",
        modes: ["default"],
        keywords: [topic.title, topic.slug].filter(Boolean),
        topic,
      });
    };

    for (const post of results.posts || []) {
      addTopic(post.topic);
    }

    for (const topic of results.topics || []) {
      addTopic(topic);
    }

    for (const user of (results.users || []).slice(0, 3)) {
      if (user?.username) {
        items.push(buildUserItem(user, context, ["default"]));
      }
    }

    for (const group of (results.groups || []).slice(0, 2)) {
      if (group?.name) {
        items.push(buildGroupItem(group, context, ["default"]));
      }
    }

    return items;
  } catch {
    return [];
  }
}

export const entitySearchProvider = {
  id: "core-entities",
  modes: ["default", "entities", "users"],
  priority: 35,
  slow: false,

  async getItems(query, context, signal) {
    if (!context?.currentUser) {
      return [];
    }

    const { isTagPrefix, isUserPrefix, isCommandPrefix, cleanTerm } =
      parseSearchQuery(query);
    if (!cleanTerm || isCommandPrefix) {
      return [];
    }

    const { scope } = context || {};

    if (scope === "entities" || isTagPrefix) {
      return fetchMatchingTags(cleanTerm, context, signal);
    }

    if (scope === "users" || isUserPrefix) {
      return fetchMatchingUsersAndGroups(cleanTerm, context, signal);
    }

    if (cleanTerm.length < 2) {
      return fetchMatchingTags(cleanTerm, context, signal);
    }

    const [tagsSettled, usersSettled] = await Promise.allSettled([
      fetchMatchingTags(cleanTerm, context, signal),
      fetchMatchingUsersAndGroups(cleanTerm, context, signal),
    ]);

    if (signal?.aborted) {
      return [];
    }

    const tagItems =
      tagsSettled.status === "fulfilled" ? tagsSettled.value : [];
    const userGroupItems =
      usersSettled.status === "fulfilled" ? usersSettled.value : [];

    const deduped = [];
    const seenIds = new Set();

    const addUnique = (item) => {
      if (!seenIds.has(item.id)) {
        seenIds.add(item.id);
        deduped.push(item);
      }
    };

    tagItems.forEach(addUnique);

    let userCount = 0;
    let groupCount = 0;
    for (const item of userGroupItems) {
      if (item.group === "users" && userCount < 5) {
        addUnique(item);
        userCount++;
      } else if (item.group === "groups" && groupCount < 3) {
        addUnique(item);
        groupCount++;
      }
    }

    return deduped;
  },
};

export const fullTextSearchProvider = {
  id: "core-search",
  modes: ["default", "entities", "users"],
  priority: 45,
  slow: true,

  async getItems(query, context, signal) {
    const { currentUser, scope, site, siteSettings } = context || {};
    const { isTagPrefix, isUserPrefix, isCommandPrefix, cleanTerm } =
      parseSearchQuery(query);

    if (
      !cleanTerm ||
      isCommandPrefix ||
      scope === "commands" ||
      site?.can_search === false ||
      !siteSettings ||
      !isValidSearchTerm(cleanTerm, siteSettings)
    ) {
      return [];
    }

    const isEntityOrUserScope =
      isTagPrefix || isUserPrefix || scope === "entities" || scope === "users";

    if (currentUser && isEntityOrUserScope) {
      return [];
    }

    const fallbackItem = !isEntityOrUserScope
      ? {
          id: `search:all:${cleanTerm}`,
          label: i18n("command_center.search_all", { query: cleanTerm }),
          icon: "magnifying-glass",
          url: getURL(`/search?q=${encodeURIComponent(cleanTerm)}`),
          group: "search",
          modes: ["default"],
          keywords: [cleanTerm],
        }
      : null;

    const searchItems = await fetchFullTextResults(cleanTerm, context, signal, {
      excludeTopics: !currentUser,
    });
    if (signal?.aborted) {
      return [];
    }

    return fallbackItem ? [...searchItems, fallbackItem] : searchItems;
  },
};
