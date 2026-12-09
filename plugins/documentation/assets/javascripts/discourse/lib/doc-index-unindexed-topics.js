import { tracked } from "@glimmer/tracking";
import { cancel } from "@ember/runloop";
import { ajax } from "discourse/lib/ajax";
import discourseDebounce from "discourse/lib/debounce";
import { withoutPrefix } from "discourse/lib/get-url";
import DiscourseURL from "discourse/lib/url";
import { sectionEntries, sectionLinks } from "./doc-index-tree.js";

const MAX_HREF_LENGTH = 2000;

const RECOUNT_DELAY = 500;
const TOPIC_PATH = /^\/t\/(?:[^/]*[^\d/][^/]*\/)?(\d+)(?:\/\d+)?\/?$/;

function sameSiteDraftHref(href) {
  if (!href?.trim()) {
    return null;
  }

  // IndexSaver truncates hrefs before resolving their topic IDs.
  const normalized = [...href.trim()].slice(0, MAX_HREF_LENGTH).join("");
  try {
    const url = new URL(normalized, DiscourseURL.origin);
    if (url.hostname !== new URL(DiscourseURL.origin).hostname) {
      return null;
    }
  } catch {
    return null;
  }
  return normalized;
}

export function topicIdFromHref(href) {
  const normalized = sameSiteDraftHref(href);
  if (!normalized || !DiscourseURL.isInternal(normalized)) {
    return null;
  }

  const pathname = new URL(normalized, DiscourseURL.origin).pathname;
  const match = TOPIC_PATH.exec(withoutPrefix(pathname));
  return match ? parseInt(match[1], 10) : null;
}

/** Sorting makes the recount key independent of sidebar order. */
export function draftTopicReferences(sections) {
  const topicIds = new Set();
  const hrefs = new Set();

  for (const { section } of sectionEntries(sections)) {
    for (const link of sectionLinks(section)) {
      const topicId = Number(link.topic_id);
      if (Number.isInteger(topicId) && topicId > 0) {
        topicIds.add(topicId);
      } else {
        const href = sameSiteDraftHref(link.href);
        if (href) {
          hrefs.add(href);
        }
      }
    }
  }

  return {
    topicIds: [...topicIds].sort((a, b) => a - b),
    hrefs: [...hrefs].sort(),
  };
}

export function draftTopicIds(sections) {
  const { topicIds, hrefs } = draftTopicReferences(sections);
  const ids = new Set(topicIds);
  for (const href of hrefs) {
    const id = topicIdFromHref(href);
    if (id) {
      ids.add(id);
    }
  }
  return ids;
}

export async function fetchUnindexedTopics(
  categoryId,
  { references, includeSubcategories, search, page = 0, countOnly = false }
) {
  const data = {
    exclude_topic_ids: references.topicIds,
    exclude_hrefs: references.hrefs,
    include_subcategories: !!includeSubcategories,
    page,
  };
  if (search?.trim()) {
    data.search = search.trim();
  }
  if (countOnly) {
    data.limit = 0;
  }

  const response = await ajax(
    `/doc-categories/indexes/${categoryId}/unindexed_topics`,
    {
      type: "POST",
      contentType: "application/json",
      data: JSON.stringify(data),
      ignoreUnsent: false,
      timeout: 30_000,
    }
  );

  const topics = response.topics || [];
  const totalCount = response.total_count ?? 0;
  return {
    topics,
    totalCount,
    hasMore: topics.length > 0 && (page + 1) * response.per_page < totalCount,
  };
}

export class UnindexedTopicsCounter {
  /** The previous count stays available while a recount is pending. */
  @tracked count = null;
  @tracked subcategoryCount = 0;
  @tracked isLoading = false;

  #categoryId;
  #key = null;
  #sequence = 0;
  #timer = null;
  #destroyed = false;

  constructor(categoryId) {
    this.#categoryId = categoryId;
  }

  update(query, { force = false, immediate = false } = {}) {
    if (this.#destroyed || !this.#categoryId) {
      return;
    }

    const key = JSON.stringify([
      query.references.topicIds,
      query.references.hrefs,
      !!query.includeSubcategories,
      !!query.checkSubcategories,
    ]);
    if (key === this.#key && !force) {
      return;
    }
    this.#key = key;
    this.isLoading = true;
    const sequence = ++this.#sequence;

    cancel(this.#timer);
    if (immediate) {
      this.#recount(query, sequence);
    } else {
      this.#timer = discourseDebounce(
        this,
        this.#recount,
        query,
        sequence,
        RECOUNT_DELAY
      );
    }
  }

  teardown() {
    this.#destroyed = true;
    cancel(this.#timer);
  }

  async #recount(query, sequence) {
    const isCurrent = () => !this.#destroyed && sequence === this.#sequence;

    try {
      const { totalCount } = await fetchUnindexedTopics(this.#categoryId, {
        ...query,
        countOnly: true,
      });
      if (!isCurrent()) {
        return;
      }
      const subcategories =
        totalCount === 0 && query.checkSubcategories
          ? await fetchUnindexedTopics(this.#categoryId, {
              ...query,
              includeSubcategories: true,
              countOnly: true,
            })
          : null;
      if (isCurrent()) {
        this.subcategoryCount = subcategories?.totalCount ?? 0;
        this.count = totalCount;
      }
    } catch {
      if (isCurrent()) {
        this.count = null;
        this.subcategoryCount = 0;
        this.#key = null;
      }
    } finally {
      if (isCurrent()) {
        this.isLoading = false;
      }
    }
  }
}
