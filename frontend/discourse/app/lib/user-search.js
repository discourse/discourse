import { cancel } from "@ember/runloop";
import { Promise } from "rsvp";
import { ajax } from "discourse/lib/ajax";
import {
  isRateLimitError,
  rateLimitWaitSeconds,
} from "discourse/lib/ajax-error";
import { camelCaseToSnakeCase } from "discourse/lib/case-converter";
import discourseDebounce from "discourse/lib/debounce";
import { isTesting } from "discourse/lib/environment";
import discourseLater from "discourse/lib/later";
import { cloneJSON } from "discourse/lib/object";
import { userPath } from "discourse/lib/url";
import { emailValid } from "discourse/lib/utilities";
import { CANCELLED_STATUS } from "discourse/ui-kit/modifiers/d-autocomplete";
import { i18n } from "discourse-i18n";

let cache = {},
  cacheKey,
  cacheTime,
  currentTerm,
  oldSearch,
  rateLimitedUntil = 0;

export function resetUserSearchCache() {
  cache = {};
  cacheKey = null;
  cacheTime = null;
  currentTerm = null;
  oldSearch = null;
  rateLimitedUntil = 0;
}

function performSearch(url, term, params, resultsFn) {
  let cached = cache[term];
  if (cached) {
    resultsFn(cloneJSON(cached));
    return;
  }

  if (rateLimitedUntil > Date.now()) {
    resultsFn(CANCELLED_STATUS);
    return;
  }

  const eagerComplete = eagerCompleteSearch(
    term,
    params.topic_id || params.category_id
  );

  if (term === "" && !eagerComplete && !params.last_seen_users) {
    // The server returns no results in this case, so no point checking
    // do not return empty list, because autocomplete will get terminated
    resultsFn(CANCELLED_STATUS);
    return;
  }

  // need to be able to cancel this
  oldSearch = ajax(url, { data: { term, ...params } });

  let returnVal = CANCELLED_STATUS;

  oldSearch
    .then(function (r) {
      const hasResults = !!(
        (r.users && r.users.length) ||
        (r.groups && r.groups.length) ||
        (r.emails && r.emails.length)
      );

      if (eagerComplete && !hasResults) {
        // we are trying to eager load, but received no results
        // do not return empty list, because autocomplete will get terminated
        r = CANCELLED_STATUS;
      }

      cache[term] = r;
      cacheTime = new Date();
      // If there is a newer search term, return null
      if (term === currentTerm) {
        returnVal = r;
      }
    })
    .catch(function (error) {
      if (isRateLimitError(error)) {
        rateLimitedUntil = Date.now() + rateLimitWaitSeconds(error) * 1000;
      }
    })
    .finally(function () {
      oldSearch = null;
      resultsFn(cloneJSON(returnVal));
    });
}

function debouncedSearch(url, term, params, resultsFn) {
  discourseDebounce(this, performSearch, url, term, params, resultsFn, 300);
}

function lowerCaseIncludes(string, term) {
  return string && term && string.toLowerCase().includes(term.toLowerCase());
}

function organizeResults(r, options) {
  if (r === CANCELLED_STATUS) {
    return r;
  }

  const exclude = options.exclude || [];

  // Sometimes the term passed contains spaces, but the search is limited
  // to the first word only.
  const term = options.term?.trim()?.split(/\s/, 1)?.[0];

  const users = [],
    emails = [],
    groups = [];

  if (r.users) {
    r.users.forEach((user) => {
      if (!exclude.includes(user.username)) {
        user.isUser = true;
        user.isMetadataMatch =
          term &&
          !lowerCaseIncludes(user.username, term) &&
          !lowerCaseIncludes(user.name, term);
        users.push(user);
      }
    });
  }

  if (options.allowEmails && emailValid(options.term)) {
    emails.push({ username: options.term, isEmail: true });
  }

  if (r.groups) {
    r.groups.forEach((group) => {
      if (!exclude.includes(group.name)) {
        group.isGroup = true;
        groups.push(group);
      }
    });
  }

  // Build prioritized list
  // These Sets are used to prevent duplicate entries in the autocomplete suggestions
  const userUsernameSet = new Set();
  const groupNameSet = new Set();

  // 1. Exact username matches
  const exactUserUsernameMatches = users.filter((u) => {
    if (u.username.toLowerCase() !== term?.toLowerCase()) {
      return false;
    }
    userUsernameSet.add(u.username);
    return true;
  });

  // 2. Exact group name matches
  const exactGroupNameMatches = groups.filter((g) => {
    if (g.name.toLowerCase() !== term?.toLowerCase()) {
      return false;
    }
    groupNameSet.add(g.name);
    return true;
  });

  // 3. Partial username matches (not already in exact matches)
  const partialUserUsernameMatches = users.filter((u) => {
    if (
      userUsernameSet.has(u.username) ||
      u.isMetadataMatch ||
      (term && !lowerCaseIncludes(u.username, term))
    ) {
      return false;
    }
    userUsernameSet.add(u.username);
    return true;
  });

  // 4. Partial group name matches (not already in exact matches)
  const partialGroupNameMatches = groups.filter((g) => {
    if (
      groupNameSet.has(g.name) ||
      (term && !lowerCaseIncludes(g.name, term))
    ) {
      return false;
    }

    groupNameSet.add(g.name);
    return true;
  });

  // 5. Exact name matches (not already included via username)
  const exactUserNameMatches = users.filter((u) => {
    if (
      userUsernameSet.has(u.username) ||
      u.name?.toLowerCase() !== term?.toLowerCase() ||
      u.isMetadataMatch
    ) {
      return false;
    }
    userUsernameSet.add(u.username);
    return true;
  });

  // 6. Partial name matches (not already included)
  const partialUserNameMatches = users.filter((u) => {
    if (
      userUsernameSet.has(u.username) ||
      !lowerCaseIncludes(u.name, term) ||
      u.isMetadataMatch
    ) {
      return false;
    }

    userUsernameSet.add(u.username);
    return true;
  });

  // 7. Exact group full_name matches
  const exactGroupFullNameMatches = groups.filter((g) => {
    if (
      groupNameSet.has(g.name) ||
      !g.full_name ||
      g.full_name?.toLowerCase() !== term?.toLowerCase()
    ) {
      return false;
    }
    groupNameSet.add(g.name);
    return true;
  });

  // 8. Partial group full_name matches (not already in exact matches)
  const partialGroupFullNameMatches = groups.filter((g) => {
    if (
      groupNameSet.has(g.name) ||
      !g.full_name ||
      !lowerCaseIncludes(g.full_name, term)
    ) {
      return false;
    }

    groupNameSet.add(g.name);
    return true;
  });

  // 9. Users with metadata match
  const metadataUserMatches = users.filter((u) => u.isMetadataMatch);

  // Build the prioritized results in the new order
  const prioritizedResults = [
    ...exactUserUsernameMatches,
    ...exactGroupNameMatches,
    ...emails,
    ...partialUserUsernameMatches,
    ...partialGroupNameMatches,
    ...exactUserNameMatches,
    ...partialUserNameMatches,
    ...exactGroupFullNameMatches,
    ...partialGroupFullNameMatches,
    ...metadataUserMatches,
  ];

  // Truncate to limit
  const results = prioritizedResults.slice(0, options.limit);

  // Only include users, emails, and groups that are actually in the results
  results.users = results.filter((item) => item.isUser);
  results.emails = results.filter((item) => item.isEmail);
  results.groups = results.filter((item) => item.isGroup);
  return results;
}

// all punctuation except for -, _ and . which are allowed in usernames
// note: these are valid in names, but will end up tripping search anyway so just skip
// this means searching for `sam saffron` is OK but if my name is `sam$ saffron` autocomplete
// will not find me, which is a reasonable compromise
//
// we also ignore if we notice a double space or a string that is only a space
const ignoreRegex =
  /([\u2000-\u206F\u2E00-\u2E7F\\'!"#$%&()*,\/:;<=>?\[\]^`{|}~])|\s\s|^\s$|^[^+]*\+[^@]*$/;

export function skipSearch(term, allowEmails, lastSeenUsers = false) {
  if (lastSeenUsers) {
    return false;
  }
  if (term.includes("@") && !allowEmails) {
    return true;
  }

  return !!term.match(ignoreRegex);
}

export function eagerCompleteSearch(term, scopedId) {
  return term === "" && !!scopedId;
}

function buildSearchParams(options, limit) {
  const params = {
    search_context: options.searchContext,
    topic_id: options.topicId,
    category_id: options.categoryId,
    include_groups: options.includeGroups,
    include_mentionable_groups: options.includeMentionableGroups,
    include_messageable_groups: options.includeMessageableGroups,
    groups: options.groupMembersOf,
    topic_allowed_users: options.allowedUsers,
    include_staged_users: options.includeStagedUsers,
    last_seen_users: options.lastSeenUsers,
    prioritized_user_id: options.prioritizedUserId,
    limit,
  };

  Object.entries(options.customUserSearchOptions || {}).forEach(
    ([key, value]) => (params[camelCaseToSnakeCase(key)] = value)
  );

  return params;
}

export default function userSearch(options) {
  if (options.term && options.term.length > 0 && options.term[0] === "@") {
    options.term = options.term.substring(1);
  }

  const term = options.term || "";
  const limit = options.limit || 6;
  const url = options.url || userPath("search/users");
  const params = buildSearchParams(options, limit);

  if (oldSearch) {
    oldSearch.abort();
    oldSearch = null;
  }

  currentTerm = term;

  return new Promise(function (resolve) {
    const newCacheKey = JSON.stringify([url, params]);

    if (new Date() - cacheTime > 30000 || cacheKey !== newCacheKey) {
      cache = {};
    }

    cacheKey = newCacheKey;

    let clearPromise;
    if (!isTesting()) {
      clearPromise = discourseLater(() => resolve(CANCELLED_STATUS), 5000);
    }

    if (skipSearch(term, options.allowEmails, options.lastSeenUsers)) {
      resolve([]);
      return;
    }

    debouncedSearch(url, term, params, function (r) {
      cancel(clearPromise);
      resolve(organizeResults(r, { ...options, limit }));
    });
  });
}

/**
 * Which groups a search may return, as the server's include flags.
 * @typedef {"visible" | "mentionable" | "messageable"} UserSearchGroups
 */

/**
 * A ranked search or lookup answer: the server's user or group fields, plus `type` and the
 * `value` a picker holds (the username, the group name, or the address).
 * @typedef {{ type: "user" | "group" | "email", value: string } & Record<string, unknown>} UserSearchRow
 */

/**
 * The user search endpoint's answer: users with a `username`, groups with a `name`, each with
 * whatever other fields the source sends.
 * @typedef {{ users?: ({ username: string } & Record<string, unknown>)[], groups?: ({ name: string } & Record<string, unknown>)[] }} UserSearchResponse
 */

const GROUP_SCOPE_OPTIONS = {
  visible: "includeGroups",
  mentionable: "includeMentionableGroups",
  messageable: "includeMessageableGroups",
};

const LOOKUP_BATCH_SIZE = 50;

function definedParams(params) {
  return Object.fromEntries(
    Object.entries(params).filter(([, value]) => value !== undefined)
  );
}

function groupScopeOptions(groups) {
  return groups ? { [GROUP_SCOPE_OPTIONS[groups]]: true } : {};
}

function toRow(result) {
  if (result.isEmail) {
    return { type: "email", value: result.username, email: result.username };
  }

  const fields = { ...result };
  delete fields.isUser;
  delete fields.isGroup;
  delete fields.isMetadataMatch;
  return result.isGroup
    ? { ...fields, type: "group", value: fields.name }
    : { ...fields, type: "user", value: fields.username };
}

/**
 * Asks the user search endpoint, or another that answers its shape, holding the rate limit wait
 * it advertises.
 *
 * @param {string} term
 * @param {object} options
 * @param {string} [options.url]
 * @param {number} options.limit
 * @param {object} options.params - Search params before they are snake_cased.
 * @returns {Promise<UserSearchResponse>}
 */
async function requestUsers(term, { url, limit, params }) {
  if (rateLimitedUntil > Date.now()) {
    throw new Error("User search is rate limited");
  }

  try {
    return await ajax(url || userPath("search/users"), {
      data: { term, ...definedParams(buildSearchParams(params, limit)) },
    });
  } catch (error) {
    if (isRateLimitError(error)) {
      rateLimitedUntil = Date.now() + rateLimitWaitSeconds(error) * 1000;
    }
    throw error;
  }
}

/**
 * Searches users (and groups or a typed email when asked) for a picker, ranked like
 * autocomplete. Every call sends its own request: callers debounce and drop superseded answers.
 * It shares autocomplete's rate limit wait, and rejects while it runs.
 *
 * @param {object} options
 * @param {string} [options.term] - A leading `@` is ignored.
 * @param {UserSearchGroups} [options.groups] - Leave out for users only.
 * @param {boolean} [options.emails] - Offers a valid typed address as a row.
 * @param {string[]} [options.exclude] - Usernames and group names to leave out, in any case.
 * @param {boolean} [options.includeStaged]
 * @param {number} [options.topicId] - Scopes the search, and lists an empty query.
 * @param {number} [options.categoryId] - Scopes the search, and lists an empty query.
 * @param {boolean} [options.recent] - Lists the users seen last for an empty query. Not with
 *   `includeStaged`, which the server doesn't combine with them.
 * @param {Record<string, unknown>} [options.searchOptions] - Extra params; camelCase keys are
 *   sent snake_cased, and unset ones aren't sent.
 * @param {string} [options.url]
 * @param {(term: string) => UserSearchResponse | PromiseLike<UserSearchResponse>} [options.load] -
 *   Answers in place of the request, empty term included; exclusion, ranking and rows still
 *   apply, and the source decides how many rows unless `limit` is given.
 * @param {number} [options.limit] - Defaults to 6 for the user search.
 * @returns {Promise<UserSearchRow[]>}
 */
export async function searchUsers({
  term = "",
  groups,
  emails = false,
  exclude = [],
  includeStaged,
  topicId,
  categoryId,
  recent,
  searchOptions,
  url,
  load,
  limit,
} = {}) {
  term = term.replace(/^@/, "");
  const scoped = eagerCompleteSearch(term, topicId || categoryId);
  // Only for an empty query: the server adds them to whatever a term finds.
  const listRecent = term === "" && recent && !scoped && !includeStaged;
  if (
    skipSearch(term, emails) ||
    (term === "" && !load && !scoped && !listRecent)
  ) {
    return [];
  }

  if (!load) {
    limit ??= 6;
  }
  const response = load
    ? await load(term)
    : await requestUsers(term, {
        url,
        limit,
        params: {
          topicId,
          categoryId,
          includeStagedUsers: includeStaged,
          lastSeenUsers: listRecent || undefined,
          customUserSearchOptions: searchOptions,
          ...groupScopeOptions(groups),
        },
      });

  // Applied before ranking, because ranking cuts to the limit and matches case sensitively.
  const excluded = new Set(exclude.map((name) => name.toLowerCase()));
  const results = organizeResults(
    {
      users: response?.users?.filter(
        (user) => !excluded.has(user.username.toLowerCase())
      ),
      groups: response?.groups?.filter(
        (group) => !excluded.has(group.name.toLowerCase())
      ),
    },
    { term, allowEmails: emails, limit }
  );

  return results.map(toRow);
}

/**
 * Looks held usernames and group names up by exact name, in any case. Each row's `value` is the
 * spelling asked for. A username wins over a group of the same name; addresses and unknown names
 * get no row. It ignores the search rate limit wait, since a held value that fails to resolve
 * stays unresolved.
 *
 * @param {string[]} names
 * @param {object} [options]
 * @param {UserSearchGroups} [options.groups] - Leave out to look up users only.
 * @param {boolean} [options.includeStaged]
 * @param {string} [options.url]
 * @returns {Promise<UserSearchRow[]>}
 */
export async function findUsersByUsernames(
  names,
  { groups, includeStaged, url } = {}
) {
  const lookups = names.filter((name) => !emailValid(name));
  if (lookups.length === 0) {
    return [];
  }

  const batches = [];
  for (let i = 0; i < lookups.length; i += LOOKUP_BATCH_SIZE) {
    batches.push(lookups.slice(i, i + LOOKUP_BATCH_SIZE));
  }

  const params = definedParams(
    buildSearchParams({
      includeStagedUsers: includeStaged,
      ...groupScopeOptions(groups),
    })
  );
  const responses = await Promise.all(
    batches.map((batch) =>
      ajax(url || userPath("search/users"), {
        data: { usernames: batch.join(","), ...params },
      })
    )
  );

  const users = new Map();
  const foundGroups = new Map();
  responses.forEach((response) => {
    response.users?.forEach((user) =>
      users.set(user.username.toLowerCase(), user)
    );
    if (groups) {
      response.groups?.forEach((group) =>
        foundGroups.set(group.name.toLowerCase(), group)
      );
    }
  });

  return lookups.flatMap((name) => {
    const user = users.get(name.toLowerCase());
    if (user) {
      return [{ ...user, type: "user", value: name }];
    }

    const group = foundGroups.get(name.toLowerCase());
    return group ? [{ ...group, type: "group", value: name }] : [];
  });
}

export function validateSearchResult(obj) {
  const expectedPropertiesMap = {
    isUser: {
      nameProperty: "username",
      translateKey: "composer.autocomplete.username_missing",
    },
    isEmail: {
      nameProperty: "username",
      translateKey: "composer.autocomplete.username_missing",
    },
    isGroup: {
      nameProperty: "name",
      translateKey: "composer.autocomplete.name_missing",
    },
  };

  for (const [isEntity, props] of Object.entries(expectedPropertiesMap)) {
    if (obj[isEntity] && !obj[props.nameProperty]) {
      throw new Error(i18n(props.translateKey));
    }
  }
  return true;
}
