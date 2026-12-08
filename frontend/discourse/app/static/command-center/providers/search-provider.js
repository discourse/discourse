import { search as searchCategoryTag } from "discourse/lib/category-tag-search";
import getURL from "discourse/lib/get-url";
import { isValidSearchTerm, searchForTerm } from "discourse/lib/search";
import userSearch from "discourse/lib/user-search";
import { scoreCommandItem } from "discourse/static/command-center/fuzzy-match";
import { buildTagUrl } from "discourse/static/command-center/url-utils";
import { CANCELLED_STATUS } from "discourse/ui-kit/modifiers/d-autocomplete";
import { i18n } from "discourse-i18n";

let activeSearchPromise = null;

function mapUsersAndGroups(result) {
  if (!result || result === CANCELLED_STATUS) {
    return [];
  }

  const items = [];

  for (const user of (result.users || []).slice(0, 8)) {
    items.push({
      id: `user:${user.username}`,
      label: user.username,
      subtitle: user.name || i18n("command_center.subtitles.user"),
      icon: "user",
      url: getURL(`/u/${encodeURIComponent(user.username)}`),
      group: "users",
      modes: ["default", "users"],
      keywords: [user.username, user.name].filter(Boolean),
    });
  }

  for (const group of (result.groups || []).slice(0, 5)) {
    items.push({
      id: `group:${group.name}`,
      label: group.full_name || group.name,
      subtitle: i18n("command_center.subtitles.group"),
      icon: "users",
      url: getURL(`/g/${encodeURIComponent(group.name)}`),
      group: "groups",
      modes: ["default", "users"],
      keywords: [group.name, group.full_name].filter(Boolean),
    });
  }

  return items;
}

async function fetchMatchingTags(term, siteSettings, signal) {
  if (!siteSettings?.tagging_enabled || !term) {
    return [];
  }

  try {
    const results = await Promise.resolve(
      searchCategoryTag(term, siteSettings)
    );
    if (signal?.aborted || !Array.isArray(results)) {
      return [];
    }

    const items = [];
    for (const entry of results) {
      if (entry.model) {
        continue;
      }

      const rawName = entry.name || entry.text;
      if (!rawName) {
        continue;
      }

      const name = rawName.endsWith("::tag") ? rawName.slice(0, -5) : rawName;
      const slug = entry.slug || name;
      const item = {
        id: `tag:${name}`,
        label: name,
        subtitle: i18n("command_center.subtitles.tag"),
        icon: "tag",
        url: buildTagUrl({ id: entry.id, name, slug: entry.slug }),
        group: "tags",
        modes: ["default", "entities"],
        keywords: [name, slug, "tag"].filter(Boolean),
      };

      if (scoreCommandItem(item, term)) {
        items.push(item);
      }
    }

    return items.slice(0, 6);
  } catch {
    return [];
  }
}

async function fetchMatchingUsersAndGroups(term, signal) {
  if (!term) {
    return [];
  }

  try {
    const result = await Promise.resolve(
      userSearch({ term, includeGroups: true })
    );
    if (signal?.aborted) {
      return [];
    }

    return mapUsersAndGroups(result).filter((item) =>
      scoreCommandItem(item, term)
    );
  } catch {
    return [];
  }
}

async function fetchFullTextResults(term, siteSettings, signal) {
  if (term.length < 2 || !isValidSearchTerm(term, siteSettings)) {
    return [];
  }

  if (activeSearchPromise?.abort) {
    activeSearchPromise.abort();
    activeSearchPromise = null;
  }

  const promise = searchForTerm(term);
  activeSearchPromise = promise;

  const abortHandler = () => {
    promise.abort?.();
    if (activeSearchPromise === promise) {
      activeSearchPromise = null;
    }
  };
  signal?.addEventListener("abort", abortHandler, { once: true });

  try {
    const results = await promise;
    if (activeSearchPromise === promise) {
      activeSearchPromise = null;
    }
    if (signal?.aborted || !results) {
      return [];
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
        subtitle: i18n("command_center.subtitles.topic"),
        icon: "comments",
        url: topic.url || getURL(`/t/${topic.slug}/${topic.id}`),
        group: "topics",
        modes: ["default"],
        keywords: [topic.title, topic.slug].filter(Boolean),
      });
    };

    for (const post of results.posts || []) {
      addTopic(post.topic);
    }

    for (const topic of results.topics || []) {
      addTopic(topic);
    }

    for (const user of (results.users || []).slice(0, 3)) {
      items.push({
        id: `user:${user.username}`,
        label: user.username,
        subtitle: user.name || i18n("command_center.subtitles.user"),
        icon: "user",
        url: getURL(`/u/${encodeURIComponent(user.username)}`),
        group: "users",
        modes: ["default"],
        keywords: [user.username, user.name].filter(Boolean),
      });
    }

    for (const group of (results.groups || []).slice(0, 2)) {
      items.push({
        id: `group:${group.name}`,
        label: group.fullName || group.name,
        subtitle: i18n("command_center.subtitles.group"),
        icon: "users",
        url: group.url || getURL(`/g/${encodeURIComponent(group.name)}`),
        group: "groups",
        modes: ["default"],
        keywords: [group.name, group.fullName].filter(Boolean),
      });
    }

    return items;
  } catch {
    if (activeSearchPromise === promise) {
      activeSearchPromise = null;
    }
    return [];
  } finally {
    signal?.removeEventListener("abort", abortHandler);
  }
}

export const searchProvider = {
  id: "core-search",
  modes: ["default", "entities", "users"],
  priority: 40,

  async getItems(query, context, signal) {
    const trimmed = query?.trim() || "";
    if (!trimmed) {
      return [];
    }

    const { scope, siteSettings } = context;
    const isTagPrefix = trimmed.startsWith("#");
    const isUserPrefix = trimmed.startsWith("@");
    const isCommandPrefix = trimmed.startsWith(">");
    const cleanTerm = trimmed.replace(/^[#@>]\s*/, "");

    if (!cleanTerm || isCommandPrefix) {
      return [];
    }

    if (scope === "entities" || isTagPrefix) {
      return fetchMatchingTags(cleanTerm, siteSettings, signal);
    }

    if (scope === "users" || isUserPrefix) {
      return fetchMatchingUsersAndGroups(cleanTerm, signal);
    }

    const fallbackItem = {
      id: `search:all:${cleanTerm}`,
      label: i18n("command_center.search_all", { query: cleanTerm }),
      icon: "magnifying-glass",
      url: getURL(`/search?q=${encodeURIComponent(cleanTerm)}`),
      group: "search",
      modes: ["default"],
      keywords: [cleanTerm],
    };

    if (cleanTerm.length < 2) {
      const tags = await fetchMatchingTags(cleanTerm, siteSettings, signal);
      if (signal?.aborted) {
        return [];
      }
      return [...tags, fallbackItem];
    }

    const [fullTextSettled, tagsSettled, usersSettled] =
      await Promise.allSettled([
        fetchFullTextResults(cleanTerm, siteSettings, signal),
        fetchMatchingTags(cleanTerm, siteSettings, signal),
        fetchMatchingUsersAndGroups(cleanTerm, signal),
      ]);

    if (signal?.aborted) {
      return [];
    }

    const fullTextItems =
      fullTextSettled.status === "fulfilled" ? fullTextSettled.value : [];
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

    fullTextItems.forEach(addUnique);
    deduped.push(fallbackItem);

    return deduped;
  },
};
