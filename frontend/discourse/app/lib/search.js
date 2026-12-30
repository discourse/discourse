import EmberObject from "@ember/object";
import { isEmpty } from "@ember/utils";
import { Promise } from "rsvp";
import HashtagAutocompleteResults from "discourse/components/hashtag-autocomplete-results";
import UserAutocompleteResults from "discourse/components/user-autocomplete-results";
import { ajax } from "discourse/lib/ajax";
import { search as searchCategoryTag } from "discourse/lib/category-tag-search";
import getURL from "discourse/lib/get-url";
import { emojiUnescape } from "discourse/lib/text";
import { TextareaAutocompleteHandler } from "discourse/lib/textarea-text-manipulation";
import { userPath } from "discourse/lib/url";
import userSearch, { validateSearchResult } from "discourse/lib/user-search";
import { escapeExpression, removeAccents } from "discourse/lib/utilities";
import Category from "discourse/models/category";
import Post from "discourse/models/post";
import Site from "discourse/models/site";
import Topic from "discourse/models/topic";
import User from "discourse/models/user";
import dAutocomplete from "discourse/ui-kit/modifiers/d-autocomplete";
import { i18n } from "discourse-i18n";

const translateResultsCallbacks = [];
export const MAX_RECENT_SEARCHES = 5; // should match backend constant with the same name

const logSearchLinkClickedCallbacks = [];

export function addLogSearchLinkClickedCallbacks(fn) {
  logSearchLinkClickedCallbacks.push(fn);
}

export function resetLogSearchLinkClickedCallbacks() {
  logSearchLinkClickedCallbacks.length = 0;
}

export function addSearchResultsCallback(callback) {
  translateResultsCallbacks.push(callback);
}

export function translateResults(results, opts) {
  opts = opts || {};

  results.topics = results.topics || [];
  results.users = results.users || [];
  results.posts = results.posts || [];
  results.categories = results.categories || [];
  results.tags = results.tags || [];
  results.groups = results.groups || [];

  const topicMap = {};
  results.topics = results.topics.map(function (topic) {
    topic = Topic.create(topic);
    topicMap[topic.id] = topic;
    return topic;
  });

  results.posts = results.posts.map((post) => {
    if (post.username) {
      post.userPath = userPath(post.username.toLowerCase());
    }
    post = Post.create(post);
    post.set("topic", topicMap[post.topic_id]);
    post.blurb = emojiUnescape(post.blurb);
    return post;
  });

  results.users = results.users.map(function (user) {
    return User.create(user);
  });

  results.categories = results.categories
    .map(function (category) {
      return Category.list().find(
        (c) => c.id === (category.id || category.model.id)
      );
    })
    .filter((item) => item != null);

  results.grouped_search_result?.extra?.categories?.forEach((category) =>
    Site.current().updateCategory(category)
  );

  results.groups = results.groups
    .map((group) => {
      const name = escapeExpression(group.name);
      const fullName = escapeExpression(group.full_name || group.display_name);
      const flairUrl = isEmpty(group.flair_url)
        ? null
        : escapeExpression(group.flair_url);
      const flairColor = escapeExpression(group.flair_color);
      const flairBgColor = escapeExpression(group.flair_bg_color);

      return {
        id: group.id,
        flairUrl,
        flairColor,
        flairBgColor,
        fullName,
        name,
        url: getURL(`/g/${name}`),
      };
    })
    .filter((item) => item != null);

  results.tags = results.tags
    .map(function (tag) {
      const id = tag.id;
      const name = escapeExpression(tag.name);
      const slug = tag.slug || `${id}-tag`;
      return EmberObject.create({
        id,
        name,
        url: getURL(`/tag/${slug}/${id}`),
      });
    })
    .filter((item) => item != null);

  return translateResultsCallbacks
    .reduce(
      (promise, callback) => promise.then((r) => callback(r)),
      Promise.resolve(results)
    )
    .then((results_) => {
      translateGroupedSearchResults(results_, opts);
      return EmberObject.create(results_);
    });
}

function translateGroupedSearchResults(results, opts) {
  results.resultTypes = [];
  const groupedSearchResult = results.grouped_search_result;
  if (groupedSearchResult) {
    [
      // We are defining the order that the result types will be
      // displayed in. We should make this customizable.
      ["topic", "posts"],
      ["category", "categories"],
      ["tag", "tags"],
      ["user", "users"],
      ["group", "groups"],
    ].forEach(function (pair) {
      const type = pair[0];
      const name = pair[1];
      if (results[name].length > 0) {
        const componentName =
          opts.searchContext?.type === "topic" && type === "topic"
            ? "post"
            : type;

        const result = {
          results: results[name],
          componentName: `search-result-${componentName}`,
          type,
          more: groupedSearchResult[`more_${name}`],
        };

        if (result.more && componentName === "topic" && opts.fullSearchUrl) {
          result.more = false;
          result.moreUrl = opts.fullSearchUrl;
        }

        results.resultTypes.push(result);
      }
    });
  }
}

export function searchForTerm(term, opts) {
  if (!opts) {
    opts = {};
  }

  // Only include the data we have
  const data = { term };
  if (opts.typeFilter) {
    data.type_filter = opts.typeFilter;
  }
  if (opts.skipSearchLog) {
    data.skip_search_log = true;
  }
  if (opts.searchForId) {
    data.search_for_id = true;
  }
  if (opts.restrictToArchetype) {
    data.restrict_to_archetype = opts.restrictToArchetype;
  }

  if (opts.searchContext) {
    data.search_context = {
      type: opts.searchContext.type,
      id: opts.searchContext.id,
      name: opts.searchContext.name,
    };
  }

  const sessionId = document.querySelector(
    "meta[name=discourse-track-view-session-id]"
  )?.content;
  const headers = sessionId
    ? { "Discourse-Pageview-Session-Id": sessionId }
    : {};

  let ajaxPromise = ajax("/search/query", { data, headers });
  const promise = ajaxPromise.then((res) => translateResults(res, opts));
  promise.abort = ajaxPromise.abort;
  return promise;
}

export function searchContextDescription(type, name) {
  if (type) {
    switch (type) {
      case "topic":
        return i18n("search.context.topic");
      case "user":
        return i18n("search.context.user", { username: name });
      case "category":
        return i18n("search.context.category", { category: name });
      case "tag":
        return i18n("search.context.tag", { tag: name });
      case "private_messages":
        return i18n("search.context.private_messages");
    }
  }
}

export function getSearchKey(args) {
  return (
    args.q +
    "|" +
    ((args.searchContext && args.searchContext.type) || "") +
    "|" +
    ((args.searchContext && args.searchContext.id) || "")
  );
}

// Patterns that bypass minimum search term length because they
// produce meaningful results on their own. Note: 't' (in:title) is
// intentionally excluded - it modifies where to search but still
// requires actual search terms.
const MIN_LENGTH_BYPASS_PATTERN =
  /^(l|r)$|order:|category:|categories:|tags?:|before:|after:|status:|user:|group:|badge:|in:|with:|#|@/i;

// Filters that scope the search to private messages. Mirrors the server-side
// set in lib/search.rb (`in:personal`, `in:messages`, `in:personal-direct`,
// `in:all-pms` — all of which set @search_pms = true).
const PM_FILTER_PATTERN = /\bin:(personal|messages|personal-direct|all-pms)\b/i;

export function searchTermScopesToPMs(searchTerm) {
  return PM_FILTER_PATTERN.test(searchTerm || "");
}

function searchTermBlocks(term) {
  return (
    (term || "")
      .match(/(([^" \t\n\x0B\f\r]+)?(("[^"]+")?))/g)
      ?.filter(Boolean) ?? []
  );
}

function searchTokens(term) {
  return searchTermBlocks(term).map((token) => {
    const block = token.replace(/["']/g, "");
    return {
      token,
      hashtag: block.match(/^#([\p{L}\p{M}0-9\-:=]+)$/iu),
      named: block.match(/^categor(?:y|ies):(.+)$/i),
      isFilter:
        /^(?:#\S+|@\S+|-?[a-z_]+:\S)/i.test(block) || /^[lrtfF]$/.test(block),
    };
  });
}

/**
 * Returns the blocks of a search term that match a filter, e.g. `/^status:/i`.
 */
export function searchTermFilters(searchTerm, filterRegex) {
  return searchTermBlocks(searchTerm).filter(
    (block) => block.search(filterRegex) !== -1
  );
}

/**
 * Replaces the first block of a search term that matches `filterRegex` with `filter`,
 * appends `filter` when no block matches, and removes the block when `filter` is empty.
 */
export function replaceSearchTermFilter(searchTerm, filterRegex, filter) {
  const term = searchTerm || "";
  const [block] = searchTermFilters(term, filterRegex);
  const index = block ? term.indexOf(block) : term.length;
  return [
    term.slice(0, index).trim(),
    filter,
    term.slice(index + (block?.length ?? 0)).trim(),
  ]
    .filter(Boolean)
    .join(" ");
}

// For name lookups on the Categories & Tags tab, approximate advanced-filter
// parsing in Search#process_advanced_search!. Plugins can register filters unknown
// to the client: over-stripping only broadens a lookup, but missing a filter
// can yield no results.
export function stripSearchFilters(term) {
  return searchTokens(term)
    .filter(({ isFilter }) => !isFilter)
    .map(({ token }) => token.replace(/^"([^"]+)"$/, "$1"))
    .join(" ")
    .trim();
}

export function categoryTagLookupTerm(term) {
  const stripped = stripSearchFilters(term);
  if (stripped) {
    return stripped;
  }

  const tokens = searchTokens(term);
  if (tokens.some(({ hashtag, named }) => hashtag || named)) {
    return "";
  }

  // The generic key:value rule deliberately over-strips; fall back to the
  // whole query when no category filter is present to find names with colons.
  return tokens
    .map(({ token }) => token.replace(/^"([^"]+)"$/, "$1"))
    .join(" ")
    .trim();
}

const POSTED_BY_FILTER = /^(?:@|user:)(\S*)$/i;

export function userLookupTerm(term) {
  return searchTokens(term)
    .map(({ token, isFilter }) => {
      const value = token.replace(/^"([^"]+)"$/, "$1");
      const postedBy = value.match(POSTED_BY_FILTER);
      if (postedBy) {
        return postedBy[1];
      }
      return isFilter ? null : value;
    })
    .filter(Boolean)
    .join(" ")
    .trim();
}

function normalizeCategoryValue(value) {
  return removeAccents((value || "").toLowerCase());
}

/** @returns {number[] | null} */
export function categoryIdsFromSearchFilters(term) {
  /** @type {Set<number> | null} */
  let scope = null;
  let categories;
  const normalized = new Map();
  for (const { hashtag, named } of searchTokens(term)) {
    if (!hashtag && !named) {
      continue;
    }

    if (!categories) {
      categories = Category.list();
      for (const category of categories) {
        normalized.set(category.id, {
          slug: normalizeCategoryValue(category.slug),
          name: normalizeCategoryValue(category.name),
        });
      }
    }
    const ids = new Set();
    const addMatch = (category, exact) => {
      for (const id of exact
        ? [category.id]
        : category.descendants.map((c) => c.id)) {
        ids.add(id);
      }
    };

    if (hashtag) {
      const [a = "", b] = hashtag[1].replace(/:+$/, "").split(":");
      const exact = a.startsWith("=");
      const slug = normalizeCategoryValue(exact ? a.slice(1) : a);
      let match;
      if (b !== undefined) {
        const childSlug = normalizeCategoryValue(b);
        if (slug && childSlug) {
          match = categories.find(
            (c) =>
              normalized.get(c.id).slug === childSlug &&
              normalized.get(c.parent_category_id)?.slug === slug
          );
        }
      } else if (slug) {
        const matches = categories.filter(
          (c) => normalized.get(c.id).slug === slug
        );
        match = matches.find((c) => !c.parent_category_id) || matches[0];
      }
      // Unlike post search, an unresolved hashtag does not fall back to a tag.
      if (match) {
        addMatch(match, exact);
      }
    } else {
      for (const member of named[1].split(",")) {
        const exact = member.startsWith("=");
        const value = normalizeCategoryValue(exact ? member.slice(1) : member);
        if (!value) {
          continue;
        }
        for (const category of categories) {
          if (
            normalized.get(category.id).slug === value ||
            normalized.get(category.id).name === value ||
            (/^\d{1,10}$/.test(value) && category.id === Number(value))
          ) {
            addMatch(category, exact);
          }
        }
      }
    }

    scope =
      scope === null ? ids : new Set([...scope].filter((id) => ids.has(id)));
  }
  return scope === null ? null : [...scope].sort((a, b) => a - b);
}

export function isValidSearchTerm(searchTerm, siteSettings) {
  if (!searchTerm) {
    return false;
  }

  const trimmed = searchTerm.trim();

  if (MIN_LENGTH_BYPASS_PATTERN.test(trimmed)) {
    return true;
  }

  return trimmed.length >= siteSettings.min_search_term_length;
}

const MIN_POSTS_PREFIX = /^min_posts:/i;
const MAX_POSTS_PREFIX = /^max_posts:/i;
const MIN_VIEWS_PREFIX = /^min_views:/i;
const MAX_VIEWS_PREFIX = /^max_views:/i;

function parseFilterNumber(value) {
  if (value == null) {
    return null;
  }

  const trimmed = String(value).trim();
  if (!trimmed.length) {
    return null;
  }

  const num = Number(trimmed);
  return Number.isFinite(num) ? num : null;
}

export function isInvalidRange(min, max) {
  const minNum = parseFilterNumber(min);
  const maxNum = parseFilterNumber(max);
  return minNum !== null && maxNum !== null && minNum > maxNum;
}

export function validateSearchRangeFilters(searchTerm) {
  if (!searchTerm) {
    return { invalidPostsRange: false, invalidViewsRange: false };
  }

  const blocks = searchTermBlocks(searchTerm);
  let minPosts = null;
  let maxPosts = null;
  let minViews = null;
  let maxViews = null;

  for (const block of blocks) {
    if (!block) {
      continue;
    }

    if (minPosts === null && MIN_POSTS_PREFIX.test(block)) {
      minPosts = block.replace(MIN_POSTS_PREFIX, "");
    } else if (maxPosts === null && MAX_POSTS_PREFIX.test(block)) {
      maxPosts = block.replace(MAX_POSTS_PREFIX, "");
    } else if (minViews === null && MIN_VIEWS_PREFIX.test(block)) {
      minViews = block.replace(MIN_VIEWS_PREFIX, "");
    } else if (maxViews === null && MAX_VIEWS_PREFIX.test(block)) {
      maxViews = block.replace(MAX_VIEWS_PREFIX, "");
    }
  }

  return {
    invalidPostsRange: isInvalidRange(minPosts, maxPosts),
    invalidViewsRange: isInvalidRange(minViews, maxViews),
  };
}

export function applySearchAutocomplete(inputElement, siteSettings, owner) {
  const autocompleteHandler = new TextareaAutocompleteHandler(inputElement);
  const modifiers = [];

  modifiers.push(
    dAutocomplete.setupAutocomplete(owner, inputElement, autocompleteHandler, {
      component: HashtagAutocompleteResults,
      key: HashtagAutocompleteResults.TRIGGER_KEY,
      autoSelectFirstSuggestion: false,
      transformComplete: (obj) => obj.text,
      dataSource: (term) => searchCategoryTag(term, siteSettings),
      fixedTextareaPosition: true,
      offset: 2,
    })
  );

  if (siteSettings.enable_mentions) {
    modifiers.push(
      dAutocomplete.setupAutocomplete(
        owner,
        inputElement,
        autocompleteHandler,
        {
          component: UserAutocompleteResults,
          key: UserAutocompleteResults.TRIGGER_KEY,
          autoSelectFirstSuggestion: false,
          transformComplete: (v) => {
            validateSearchResult(v);
            return v.username || v.name;
          },
          dataSource: (term) => userSearch({ term, includeGroups: true }),
          fixedTextareaPosition: true,
          offset: 2,
        }
      )
    );
  }

  return modifiers;
}

export function updateRecentSearches(currentUser, term) {
  if (!term) {
    return;
  }

  let recentSearches = Object.assign(currentUser.recent_searches || []);

  if (recentSearches.includes(term)) {
    recentSearches = recentSearches.filter((item) => item !== term);
  } else if (recentSearches.length === MAX_RECENT_SEARCHES) {
    recentSearches.pop();
  }

  recentSearches.unshift(term);
  currentUser.set("recent_searches", recentSearches);

  // kept in step so a just-run search orders against other histories by time
  const detailed = (currentUser.recent_searches_detailed || []).filter(
    (entry) => entry.term !== term
  );
  detailed.unshift({ term, at: new Date().toISOString() });
  currentUser.set(
    "recent_searches_detailed",
    detailed.slice(0, MAX_RECENT_SEARCHES)
  );
}

export function logSearchLinkClick(params) {
  if (
    logSearchLinkClickedCallbacks.length &&
    !logSearchLinkClickedCallbacks.some((fn) => fn(params))
  ) {
    // Return early if any callbacks return false
    return;
  }

  ajax("/search/click", {
    type: "POST",
    data: {
      search_log_id: params.searchLogId,
      search_result_id: params.searchResultId,
      search_result_type: params.searchResultType,
    },
  });
}

/**
 * reciprocallyRankedList() makes use of the Reciprocal Ranking Fusion Algorithm (RRF)
 *
 * A method used to combine rankings from multiple sources
 * to aggregate them to provide a single improved ranking
 *
 * RRF = 1 / k + r(d)
 *
 * k = a constant, small positive value to avoid division by zero
 * r(d) = the reciprocal rank of the item in the ranking list
 *
 *
 * @param {Array} lists - an array of arrays containing the results from each source
 * The passed-in list must include the properties specified in the `identifiers` array
 * @param {Array} identifiers - an array of property names used to identify items in the ranking lists
 *
 * Example Usage: reciprocallyRankedList([list1, list2, list3], ["id", "topic_id", "uuid"])
 *
 **/
export function reciprocallyRankedList(lists, identifiers) {
  const k = 5;

  if (lists.length === 1) {
    return lists;
  }

  if (lists.length !== identifiers.length) {
    throw new Error("The number of lists must match the number of identifiers");
  }

  if (lists.length === 0) {
    throw new Error("Lists must not be an empty array");
  }

  // Assign a reciprocal rank to each result
  lists.forEach((list) => {
    list.forEach((listItem, index) => {
      const identifierValues = identifiers.map((id) => listItem[id]);
      const itemKey = identifierValues.join("_");
      listItem.reciprocalRank = 1 / (index + k);
      listItem.itemKey = itemKey;
    });
  });

  // Combine lists into a single list
  const combinedList = [].concat(...lists);

  // Remove duplicates and sum reciprocal ranks based on identifiers
  const resultMap = new Map();
  combinedList.forEach((result) => {
    const existingResult = resultMap.get(result.itemKey);
    if (!existingResult) {
      resultMap.set(result.itemKey, result);
    } else {
      // Sum reciprocal ranks for duplicates
      existingResult.reciprocalRank += result.reciprocalRank;
    }
  });

  // Convert the map values back to an array
  const uniqueResults = Array.from(resultMap.values());

  // Sort the results by reciprocal ranking
  const sortedResults = uniqueResults.sort(
    (a, b) => b.reciprocalRank - a.reciprocalRank
  );

  return sortedResults;
}
