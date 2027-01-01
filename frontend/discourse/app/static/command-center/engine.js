import {
  getExternalActions,
  getExternalProviders,
} from "discourse/lib/command-center/registry";
import getURL from "discourse/lib/get-url";
import { findRoute } from "discourse/lib/mobile-tab-bar";
import DiscourseURL from "discourse/lib/url";
import {
  highlightSegments,
  MATCH_TIER,
  scoreCommandItem,
} from "discourse/static/command-center/fuzzy-match";
import { actionsProvider } from "discourse/static/command-center/providers/actions-provider";
import {
  adminFeatureActionsProvider,
  adminNavProvider,
  adminProvider,
  cachedAdminCatalogProvider,
  preloadAdminFeatureIndex,
  preloadAdminSearchData,
} from "discourse/static/command-center/providers/admin-provider";
import { navigationProvider } from "discourse/static/command-center/providers/navigation-provider";
import {
  awaitAbortable,
  entitySearchProvider,
  fullTextSearchProvider,
} from "discourse/static/command-center/providers/search-provider";
import {
  normalizeUrl,
  sanitizeCommandUrl,
  sanitizeHexColor,
  sanitizeImageUrl,
} from "discourse/static/command-center/url-utils";
import { i18n } from "discourse-i18n";

const RECENTS_STORE_KEY = "command-center-recents";
const MAX_RECENT_ITEMS = 8;
const MAX_SYNC_RESULTS = 30;
const MAX_PLUGIN_GROUP_ITEMS = 4;
const MAX_PRIORITIZED_GROUP_ITEMS = 6;
const OFFER_PENALTY = 300;
const VALID_PREFIX_TYPES = new Set([
  "icon",
  "emoji",
  "image",
  "text",
  "square",
]);

const GROUP_ORDER = [
  "composer",
  "contextual",
  "recent",
  "navigation",
  "actions",
  "user",
  "categories",
  "tags",
  "admin",
  "reports",
  "admin_settings",
  "topics",
  "users",
  "groups",
  "search",
];

const ADMIN_GROUP_ORDER = [
  "composer",
  "contextual",
  "recent",
  "admin",
  "reports",
  "admin_settings",
  "navigation",
  "actions",
  "user",
  "categories",
  "tags",
  "topics",
  "users",
  "groups",
  "search",
];

const CORE_GROUP_SET = new Set(GROUP_ORDER);
const NON_DEDUP_GROUPS = new Set([
  "composer",
  "recent",
  "contextual",
  "search",
]);
const MAX_GROUP_MATCH_TIER = {
  tags: MATCH_TIER.WORD,
  topics: MATCH_TIER.WORD,
};
const SCOPE_FALLBACK_GROUPS = {
  commands: new Set(["actions", "composer", "contextual"]),
  entities: new Set(["categories", "tags"]),
  users: new Set(["users", "groups"]),
  admin: new Set(["admin", "reports", "admin_settings"]),
};

// adminNavProvider isn't cached here: its pages change once the new admin
// navigation's feature index loads.
const CORE_SYNC_PROVIDERS = new Set([navigationProvider, actionsProvider]);
// Cache autodiscovered navigation/action snapshots for the lifetime of a modal open.
const coreSyncCache = new WeakMap();

function stripQueryPrefix(query) {
  const trimmed = query.trim();
  if (
    trimmed.startsWith(">") ||
    trimmed.startsWith("#") ||
    trimmed.startsWith("@")
  ) {
    return trimmed.slice(1).trim();
  }
  return trimmed;
}

function resolveQueryScope(trimmedQuery, explicitScope) {
  if (explicitScope) {
    return explicitScope;
  }

  if (trimmedQuery.startsWith(">")) {
    return "commands";
  }

  if (trimmedQuery.startsWith("#")) {
    return "entities";
  }

  if (trimmedQuery.startsWith("@")) {
    return "users";
  }

  return null;
}

function recentsStoreKey(currentUser) {
  const siteScope = getURL("/") || "/";
  const userScope = currentUser?.id ? `u:${currentUser.id}` : "anon";
  return `${RECENTS_STORE_KEY}:${siteScope}:${userScope}`;
}

function readRecentsStore(keyValueStore, currentUser) {
  return keyValueStore?.getObject(recentsStoreKey(currentUser)) || {};
}

function sanitizeBadgeFields(item) {
  if (item.badgeCount == null && item.badgeHighlight == null) {
    return item;
  }

  const safeBadgeCount =
    typeof item.badgeCount === "number" &&
    Number.isFinite(item.badgeCount) &&
    item.badgeCount >= 1
      ? Math.floor(item.badgeCount)
      : undefined;

  return {
    ...item,
    badgeCount: safeBadgeCount,
    badgeHighlight: safeBadgeCount && item.badgeHighlight ? true : undefined,
  };
}

function sanitizePrefixFields(item) {
  const withSafeBadges = sanitizeBadgeFields(item);
  if (
    withSafeBadges.prefixType == null &&
    withSafeBadges.prefixValue == null &&
    withSafeBadges.prefixColor == null &&
    withSafeBadges.prefixBadge == null &&
    withSafeBadges.prefixActive == null
  ) {
    return withSafeBadges;
  }

  const safeColor = sanitizeHexColor(withSafeBadges.prefixColor) || undefined;
  const safeBadge =
    typeof withSafeBadges.prefixBadge === "string" &&
    withSafeBadges.prefixBadge.trim()
      ? withSafeBadges.prefixBadge.trim()
      : undefined;
  const safeActive = withSafeBadges.prefixActive ? true : undefined;

  let safeValue = null;
  if (VALID_PREFIX_TYPES.has(withSafeBadges.prefixType)) {
    if (withSafeBadges.prefixType === "image") {
      safeValue = sanitizeImageUrl(withSafeBadges.prefixValue);
    } else if (withSafeBadges.prefixType === "text") {
      if (
        typeof withSafeBadges.prefixValue === "number" &&
        Number.isFinite(withSafeBadges.prefixValue)
      ) {
        safeValue = String(withSafeBadges.prefixValue);
      } else if (
        typeof withSafeBadges.prefixValue === "string" &&
        withSafeBadges.prefixValue.trim()
      ) {
        safeValue = withSafeBadges.prefixValue.trim();
      }
    } else if (withSafeBadges.prefixType === "square") {
      const rawColors = Array.isArray(withSafeBadges.prefixValue)
        ? withSafeBadges.prefixValue
        : typeof withSafeBadges.prefixValue === "string"
          ? [withSafeBadges.prefixValue]
          : [];
      const validColors = rawColors
        .map((color) => sanitizeHexColor(color))
        .filter(Boolean)
        .slice(0, 2);
      if (validColors.length > 0) {
        safeValue = validColors;
      }
    } else if (
      typeof withSafeBadges.prefixValue === "string" &&
      withSafeBadges.prefixValue.trim()
    ) {
      safeValue = withSafeBadges.prefixValue.trim();
    }
  }

  if (!safeValue) {
    return {
      ...withSafeBadges,
      prefixType: undefined,
      prefixValue: undefined,
      prefixColor: undefined,
      prefixBadge: undefined,
      prefixActive: undefined,
    };
  }

  return {
    ...withSafeBadges,
    prefixType: withSafeBadges.prefixType,
    prefixValue: safeValue,
    prefixColor: safeColor,
    prefixBadge: safeBadge,
    prefixActive:
      withSafeBadges.prefixType === "image" ? safeActive : undefined,
  };
}

export function sanitizeItem(item) {
  if (!item || typeof item !== "object") {
    return null;
  }

  const hasChildrenArray = Array.isArray(item.children);
  const sanitizedChildren = hasChildrenArray
    ? item.children
        .map(sanitizeItem)
        .filter(Boolean)
        .map((child) => ({ ...child, _submenuPick: true }))
    : item.children;
  const hasValidChildren = hasChildrenArray && sanitizedChildren.length > 0;
  const hasGetChildren = typeof item.getChildren === "function";
  const hasPerform = typeof item.perform === "function";
  const hasPanel = Boolean(item.panel?.component);
  const safeUrl =
    item.url == null ? undefined : sanitizeCommandUrl(item.url) || undefined;

  if (
    !safeUrl &&
    !hasPerform &&
    !hasValidChildren &&
    !hasGetChildren &&
    !hasPanel
  ) {
    if (item.url != null || hasChildrenArray) {
      return null;
    }
    return sanitizePrefixFields(item);
  }

  if (item.url == null && !hasChildrenArray) {
    return sanitizePrefixFields(item);
  }

  return sanitizePrefixFields({
    ...item,
    ...(item.url != null ? { url: safeUrl } : {}),
    ...(hasChildrenArray
      ? { children: hasValidChildren ? sanitizedChildren : undefined }
      : {}),
  });
}

function frecencyBonus(itemId, counts) {
  const entry = counts?.[itemId];
  if (!entry) {
    return 0;
  }

  const ageMs = Date.now() - (entry.lastUsedAt || 0);
  let recencyBoost = 0;
  if (ageMs < 24 * 60 * 60 * 1000) {
    recencyBoost = 5;
  } else if (ageMs < 7 * 24 * 60 * 60 * 1000) {
    recencyBoost = 2;
  }

  return Math.min(15, (entry.count || 0) * 2 + recencyBoost);
}

// What an item's own flags add to its match. An offer, like "Turn on Chat" for
// "chat", stays below what the query names: enter runs the first item.
function flagBonus(item) {
  return (item.prioritized ? 20 : 0) - (item.isOffer ? OFFER_PENALTY : 0);
}

function matchesScope(item, scope) {
  if (!scope) {
    return !item.modes || item.modes.includes("default");
  }

  if (item.modes) {
    return item.modes.includes(scope);
  }

  return Boolean(SCOPE_FALLBACK_GROUPS[scope]?.has(item.group));
}

function effectiveMatchTier(item, matchTier) {
  if (!matchTier) {
    return 0;
  }

  const cap = MAX_GROUP_MATCH_TIER[item.group];
  return cap ? Math.min(matchTier, cap) : matchTier;
}

function emptyQueryItems(scopedItems, scope, store, { isAdmin = false } = {}) {
  const withPlainSegments = (item) => ({
    ...item,
    labelSegments: [{ text: item.label || "", match: false }],
  });

  if (scope === "commands") {
    return scopedItems.map(withPlainSegments);
  }

  if (scope === "entities") {
    return scopedItems.slice(0, 15).map(withPlainSegments);
  }

  if (scope === "admin") {
    const adminItems = [];
    const reportItems = [];

    for (const item of scopedItems) {
      if (item.group === "reports") {
        if (reportItems.length < 10) {
          reportItems.push(withPlainSegments(item));
        }
      } else if (adminItems.length < 15) {
        adminItems.push(withPlainSegments(item));
      }
    }

    return [...adminItems, ...reportItems];
  }

  if (scope) {
    return [];
  }

  const scopedById = new Map();
  const scopedByUrl = new Map();
  for (const item of scopedItems) {
    if (item.id && !scopedById.has(item.id)) {
      scopedById.set(item.id, item);
    }
    const normalized = normalizeUrl(item.url);
    if (normalized && !scopedByUrl.has(normalized)) {
      scopedByUrl.set(normalized, item);
    }
  }

  const prioritizedGroupSet = new Set();
  for (const item of scopedItems) {
    if (item.prioritized && item.group && !CORE_GROUP_SET.has(item.group)) {
      prioritizedGroupSet.add(item.group);
    }
  }

  const composer = [];
  const contextual = [];
  const admin = [];
  const actions = [];
  const navigation = [];
  const prioritizedPluginGroups = new Map();
  const pluginGroups = new Map();

  for (const item of scopedItems) {
    if (item.group === "composer") {
      if (composer.length < MAX_PRIORITIZED_GROUP_ITEMS) {
        composer.push(withPlainSegments(item));
      }
    } else if (item.group === "contextual") {
      contextual.push(withPlainSegments(item));
    } else if (isAdmin && item.group === "admin") {
      if (admin.length < 6) {
        admin.push(withPlainSegments(item));
      }
    } else if (item.group === "actions") {
      if (actions.length < 4) {
        actions.push(withPlainSegments(item));
      }
    } else if (item.group === "navigation") {
      if (navigation.length < 6) {
        navigation.push(withPlainSegments(item));
      }
    } else if (prioritizedGroupSet.has(item.group)) {
      let buckets = prioritizedPluginGroups.get(item.group);
      if (!buckets) {
        buckets = { prioritized: [], rest: [] };
        prioritizedPluginGroups.set(item.group, buckets);
      }
      if (item.prioritized) {
        if (buckets.prioritized.length < MAX_PRIORITIZED_GROUP_ITEMS) {
          buckets.prioritized.push(withPlainSegments(item));
        }
      } else if (buckets.rest.length < MAX_PRIORITIZED_GROUP_ITEMS) {
        buckets.rest.push(withPlainSegments(item));
      }
    } else if (!CORE_GROUP_SET.has(item.group)) {
      const list = pluginGroups.get(item.group) || [];
      if (list.length < MAX_PLUGIN_GROUP_ITEMS) {
        list.push(withPlainSegments(item));
        pluginGroups.set(item.group, list);
      }
    }
  }

  const prioritizedPluginItems = Array.from(
    prioritizedPluginGroups.values()
  ).flatMap((buckets) =>
    [...buckets.prioritized, ...buckets.rest].slice(
      0,
      MAX_PRIORITIZED_GROUP_ITEMS
    )
  );
  const prioritizedIds = new Set(
    prioritizedPluginItems.map((item) => item.id).filter(Boolean)
  );

  const recentItems = [];
  for (const recent of (store.recents || []).slice(0, MAX_RECENT_ITEMS)) {
    let safeUrl = null;
    if (recent.url != null) {
      safeUrl = sanitizeCommandUrl(recent.url);
      if (!safeUrl) {
        continue;
      }
    }

    const liveItem =
      scopedById.get(recent.id) ||
      (safeUrl ? scopedByUrl.get(normalizeUrl(safeUrl)) : null);
    if (
      !liveItem ||
      (liveItem.id && prioritizedIds.has(liveItem.id)) ||
      liveItem.group === "contextual" ||
      liveItem.group === "composer"
    ) {
      continue;
    }

    recentItems.push({
      ...liveItem,
      group: "recent",
      groupLabel: undefined,
      prioritized: false,
      lowPriority: false,
      modes: ["default"],
      labelSegments: [{ text: liveItem.label || "", match: false }],
    });
    if (recentItems.length >= 4) {
      break;
    }
  }

  return [
    ...composer,
    ...prioritizedPluginItems,
    ...contextual,
    ...recentItems,
    ...admin,
    ...navigation,
    ...actions,
    ...Array.from(pluginGroups.values()).flat(),
  ];
}

function runSyncProvider(
  provider,
  query,
  effectiveContext,
  activeMode,
  cacheKey
) {
  if (CORE_SYNC_PROVIDERS.has(provider) && cacheKey) {
    let providerCache = coreSyncCache.get(cacheKey);
    if (!providerCache) {
      providerCache = new Map();
      coreSyncCache.set(cacheKey, providerCache);
    }

    const entryKey = `${provider.id}:${activeMode}`;
    if (providerCache.has(entryKey)) {
      return providerCache.get(entryKey);
    }

    const result = provider.getItems("", effectiveContext);
    const items = Array.isArray(result) ? result : [];
    providerCache.set(entryKey, items);
    return items;
  }

  return provider.getItems(query, effectiveContext);
}

export function preloadProviders(context) {
  if (!context) {
    return Promise.resolve([]);
  }

  const tasks = [
    preloadAdminSearchData(context),
    preloadAdminFeatureIndex(context),
  ];

  for (const provider of getExternalProviders()) {
    try {
      const result = provider.preload?.(context);
      if (result) {
        tasks.push(result);
      }
    } catch {
      // Keep preloading resilient if an extension provider throws.
    }
  }

  return Promise.allSettled(tasks);
}

export function buildContext(owner, { composerToolbarEvent = null } = {}) {
  const composer = owner?.lookup("service:composer");
  const router = owner?.lookup("service:router");
  const discovery = owner?.lookup("service:discovery");
  const routeName = router?.currentRouteName;
  const isAdmin = Boolean(
    routeName?.startsWith("admin") ||
    router?.currentURL === "/admin" ||
    router?.currentURL?.startsWith("/admin/")
  );

  const topic = routeName?.startsWith("topic.")
    ? owner.lookup("controller:topic")?.model || null
    : null;

  const category = discovery?.category || null;
  const tag = discovery?.tag || null;
  const noSubcategories = Boolean(discovery?.noSubcategories);

  const user = findRoute(router?.currentRoute, "user")
    ? owner.lookup("controller:user")?.model || null
    : null;

  return {
    owner,
    routeName,
    currentURL: router?.currentURL,
    isAdmin,
    topic,
    category,
    tag,
    noSubcategories,
    user,
    scope: null,
    a11y: owner?.lookup("service:a11y"),
    appEvents: owner?.lookup("service:app-events"),
    awaitAbortable,
    composer,
    composerToolbarEvent:
      composerToolbarEvent ??
      (composer?.model?.viewOpenOrFullscreen
        ? composer.createToolbarEvent?.() || null
        : null),
    currentUser: owner?.lookup("service:current-user"),
    discovery,
    interfaceColor: owner?.lookup("service:interface-color"),
    keyboardShortcuts: owner?.lookup("service:keyboard-shortcuts"),
    keyValueStore: owner?.lookup("service:key-value-store"),
    modal: owner?.lookup("service:modal"),
    router,
    scoreCommandItem,
    session: owner?.lookup("service:session"),
    sessionCache: new Map(),
    sidebarState: owner?.lookup("service:sidebar-state"),
    site: owner?.lookup("service:site"),
    siteSettings: owner?.lookup("service:site-settings"),
  };
}

export function getSyncItems({
  query = "",
  scope = null,
  context,
  owner,
} = {}) {
  const resolvedContext = context || buildContext(owner);
  const trimmed = query.trim();
  const effectiveScope = resolveQueryScope(trimmed, scope);
  const effectiveContext = {
    ...resolvedContext,
    scope: effectiveScope,
  };
  const activeMode = effectiveScope || "default";
  const providers = [
    navigationProvider,
    actionsProvider,
    adminNavProvider,
    cachedAdminCatalogProvider,
    ...getExternalProviders().filter((provider) => !provider.async),
  ].sort((a, b) => (a.priority ?? 50) - (b.priority ?? 50));

  const rawItems = [];

  for (const provider of providers) {
    if (provider.modes && !provider.modes.includes(activeMode)) {
      continue;
    }

    try {
      const result = runSyncProvider(
        provider,
        query,
        effectiveContext,
        activeMode,
        context || null
      );
      if (Array.isArray(result)) {
        rawItems.push(...result);
      }
    } catch {
      // Keep the palette resilient if an extension provider throws.
    }
  }

  for (const action of getExternalActions()) {
    try {
      const modes = action.modes || ["default", "commands"];
      if (!modes.includes(activeMode)) {
        continue;
      }
      if (action.condition && !action.condition(effectiveContext)) {
        continue;
      }
      rawItems.push({
        group: "actions",
        ...action,
        modes,
      });
    } catch {
      // Keep the palette resilient if an extension action throws.
    }
  }

  const scopedItems = rawItems
    .map(sanitizeItem)
    .filter((item) => item && matchesScope(item, effectiveScope));
  const store = readRecentsStore(
    effectiveContext.keyValueStore,
    effectiveContext.currentUser
  );
  const matchQuery = stripQueryPrefix(trimmed);

  if (!trimmed || !matchQuery) {
    return emptyQueryItems(scopedItems, effectiveScope, store, {
      isAdmin: effectiveContext.isAdmin,
    });
  }

  const isDefaultAdminBlocked = !effectiveScope && matchQuery.length < 2;

  const scored = [];
  for (const item of scopedItems) {
    if (isDefaultAdminBlocked && item.group === "admin") {
      continue;
    }

    const match = scoreCommandItem(item, matchQuery);
    if (!match) {
      continue;
    }

    const bonus =
      frecencyBonus(item.id, store.counts) +
      (item.group === "contextual" || item.group === "composer" ? 20 : 0) +
      (effectiveContext.isAdmin && item.group === "admin" ? 10 : 0) +
      flagBonus(item) +
      (item.primaryNav ? 15 : 0);

    scored.push({
      ...item,
      score: match.score + bonus,
      matchTier: effectiveMatchTier(item, match.matchTier),
      labelSegments:
        item.group !== "search"
          ? highlightSegments(item.label, match.labelRanges)
          : [{ text: item.label || "", match: false }],
    });
  }

  scored.sort((a, b) => b.score - a.score);

  const maxAdminResults =
    effectiveScope === "admin" ? 20 : effectiveContext.isAdmin ? 15 : 8;
  let adminCount = 0;
  const results = [];

  for (const item of scored) {
    if (item.group === "admin") {
      if (adminCount >= maxAdminResults) {
        continue;
      }
      adminCount++;
    }

    results.push(item);
    if (results.length >= MAX_SYNC_RESULTS) {
      break;
    }
  }

  return results;
}

function formatAsyncProviderItems(
  rawItems,
  { effectiveScope, matchQuery, store }
) {
  const items = [];
  if (!Array.isArray(rawItems)) {
    return items;
  }

  for (const rawItem of rawItems) {
    const item = sanitizeItem(rawItem);
    if (!item || !matchesScope(item, effectiveScope)) {
      continue;
    }

    if (matchQuery) {
      const match = scoreCommandItem(item, matchQuery);
      items.push({
        ...item,
        _async: true,
        score:
          (match?.score || 100) +
          frecencyBonus(item.id, store.counts) +
          flagBonus(item),
        matchTier: match ? effectiveMatchTier(item, match.matchTier) : 0,
        labelSegments:
          match && item.group !== "search"
            ? highlightSegments(item.label, match.labelRanges)
            : [{ text: item.label || "", match: false }],
      });
    } else {
      items.push({
        ...item,
        _async: true,
        labelSegments: [{ text: item.label || "", match: false }],
      });
    }
  }

  return items;
}

export function filterStaleAsyncItems(
  items,
  { query = "", scope = null, context } = {}
) {
  if (!Array.isArray(items) || items.length === 0) {
    return [];
  }

  const trimmed = query.trim();
  const effectiveScope = resolveQueryScope(trimmed, scope);
  const matchQuery = stripQueryPrefix(trimmed);
  if (!matchQuery) {
    return [];
  }

  const resolvedContext = context || {};
  const isDefaultAdminBlocked = !effectiveScope && matchQuery.length < 2;
  const store = readRecentsStore(
    resolvedContext.keyValueStore,
    resolvedContext.currentUser
  );

  const filtered = [];
  for (const item of items) {
    if (
      !item ||
      item.group === "search" ||
      !matchesScope(item, effectiveScope) ||
      (isDefaultAdminBlocked && SCOPE_FALLBACK_GROUPS.admin.has(item.group))
    ) {
      continue;
    }

    const match = scoreCommandItem(item, matchQuery);
    if (!match) {
      continue;
    }

    filtered.push({
      ...item,
      score:
        match.score + frecencyBonus(item.id, store.counts) + flagBonus(item),
      matchTier: effectiveMatchTier(item, match.matchTier),
      labelSegments:
        item.group !== "search"
          ? highlightSegments(item.label, match.labelRanges)
          : [{ text: item.label || "", match: false }],
    });
  }

  return filtered;
}

export async function getAsyncItems({
  query = "",
  scope = null,
  context,
  owner,
  signal,
  onProviderUpdate,
} = {}) {
  const trimmed = query.trim();
  const effectiveScope = resolveQueryScope(trimmed, scope);
  const effectiveContext = {
    ...(context || buildContext(owner)),
    scope: effectiveScope,
  };
  const activeMode = effectiveScope || "default";
  const providers = [
    ...(effectiveContext.siteSettings?.admin_new_navigation
      ? [adminFeatureActionsProvider]
      : []),
    adminProvider,
    entitySearchProvider,
    fullTextSearchProvider,
    ...getExternalProviders().filter((provider) => provider.async),
  ].sort((a, b) => (a.priority ?? 50) - (b.priority ?? 50));

  const matchingProviders = providers.filter(
    (provider) => !provider.modes || provider.modes.includes(activeMode)
  );
  const matchingProviderIds = matchingProviders.map((provider) => provider.id);
  const fastProviderIds = matchingProviders
    .filter((provider) => !provider.slow)
    .map((provider) => provider.id);

  const matchQuery = stripQueryPrefix(trimmed);
  const store = readRecentsStore(
    effectiveContext.keyValueStore,
    effectiveContext.currentUser
  );

  const settled = await Promise.allSettled(
    matchingProviders.map(async (provider) => {
      try {
        const rawItems = await Promise.resolve().then(() =>
          provider.getItems(query, effectiveContext, signal)
        );
        if (signal?.aborted) {
          return [];
        }

        const formatted = formatAsyncProviderItems(rawItems, {
          effectiveScope,
          matchQuery,
          store,
        });

        if (typeof onProviderUpdate === "function") {
          onProviderUpdate({
            providerId: provider.id,
            items: formatted,
            isSlow: Boolean(provider.slow),
            matchingProviderIds,
            fastProviderIds,
          });
        }

        return formatted;
      } catch {
        if (!signal?.aborted && typeof onProviderUpdate === "function") {
          onProviderUpdate({
            providerId: provider.id,
            items: [],
            isSlow: Boolean(provider.slow),
            matchingProviderIds,
            fastProviderIds,
          });
        }
        return [];
      }
    })
  );

  if (signal?.aborted) {
    return [];
  }

  const items = [];
  for (const entry of settled) {
    if (entry.status === "fulfilled" && Array.isArray(entry.value)) {
      items.push(...entry.value);
    }
  }

  return items;
}

export function groupItems(
  items,
  { isAdmin = false, lockedLayout = null } = {}
) {
  const seenIds = new Set();
  const seenNavUrlItems = new Map();
  const groupsMap = new Map();
  const prioritizedGroups = new Set();
  const lockedGroupOrder = new Map();
  const lockedItemIds = new Set();

  if (Array.isArray(lockedLayout?.groupOrder)) {
    lockedLayout.groupOrder.forEach((key, index) => {
      lockedGroupOrder.set(key, index);
      const itemMap = lockedLayout.itemOrderByGroup?.get(key);
      if (itemMap) {
        for (const id of itemMap.keys()) {
          lockedItemIds.add(id);
        }
      }
    });
  }

  for (const item of items) {
    if (!item || seenIds.has(item.id)) {
      continue;
    }

    const groupKey = item.group || "navigation";
    const normalizedUrl = normalizeUrl(item.url);
    const isDedupEligible = normalizedUrl && !NON_DEDUP_GROUPS.has(groupKey);

    if (isDedupEligible && seenNavUrlItems.has(normalizedUrl)) {
      const existing = seenNavUrlItems.get(normalizedUrl);
      if (
        !lockedItemIds.has(existing.item.id) &&
        existing.groupKey === "navigation" &&
        groupKey !== "navigation" &&
        !(existing.item.primaryNav && groupKey === "admin" && !isAdmin)
      ) {
        const navGroup = groupsMap.get("navigation");
        if (navGroup) {
          const existingIndex = navGroup.items.indexOf(existing.item);
          if (existingIndex !== -1) {
            navGroup.items.splice(existingIndex, 1);
          }
          if (navGroup.items.length === 0) {
            groupsMap.delete("navigation");
          }
        }
      } else {
        continue;
      }
    }

    seenIds.add(item.id);
    if (isDedupEligible) {
      seenNavUrlItems.set(normalizedUrl, { groupKey, item });
    }

    if (!groupsMap.has(groupKey)) {
      const label = CORE_GROUP_SET.has(groupKey)
        ? i18n(`command_center.groups.${groupKey}`)
        : item.groupLabel || groupKey;
      groupsMap.set(groupKey, { key: groupKey, label, items: [] });
    }

    groupsMap.get(groupKey).items.push(item);
    if (item.prioritized && groupKey !== "recent") {
      prioritizedGroups.add(groupKey);
    }
  }

  const lowPriorityGroups = new Set();

  for (const [groupKey, group] of groupsMap.entries()) {
    const isPrioritized = prioritizedGroups.has(groupKey);
    const hasLowPriority = group.items.some((entry) =>
      Boolean(entry.lowPriority)
    );
    if (
      groupKey !== "recent" &&
      groupKey !== "search" &&
      !isPrioritized &&
      group.items.length > 0 &&
      group.items.every((entry) => Boolean(entry.lowPriority))
    ) {
      lowPriorityGroups.add(groupKey);
    }
    const hasScoredItem = group.items.some(
      (entry) => typeof entry.score === "number"
    );
    const lockedItemOrder = lockedLayout?.itemOrderByGroup?.get(groupKey);

    const compareUnlockedItems = (a, b) => {
      if (isPrioritized) {
        const prioDiff =
          Number(Boolean(b.prioritized)) - Number(Boolean(a.prioritized));
        if (prioDiff !== 0) {
          return prioDiff;
        }
      }
      if (hasLowPriority) {
        const lowDiff =
          Number(Boolean(a.lowPriority)) - Number(Boolean(b.lowPriority));
        if (lowDiff !== 0) {
          return lowDiff;
        }
      }
      return (b.score || 0) - (a.score || 0);
    };

    if (lockedItemOrder?.size > 0) {
      const lockedItems = [];
      const newItems = [];

      for (const entry of group.items) {
        if (lockedItemOrder.has(entry.id)) {
          lockedItems.push(entry);
        } else {
          newItems.push(entry);
        }
      }

      lockedItems.sort(
        (a, b) => lockedItemOrder.get(a.id) - lockedItemOrder.get(b.id)
      );
      if (isPrioritized || hasLowPriority || hasScoredItem) {
        newItems.sort(compareUnlockedItems);
      }
      group.items = [...lockedItems, ...newItems];
    } else if (isPrioritized || hasLowPriority || hasScoredItem) {
      group.items.sort(compareUnlockedItems);
    }
  }

  const groupOrder = isAdmin ? ADMIN_GROUP_ORDER : GROUP_ORDER;
  const unknownGroupOrder = groupOrder.indexOf("tags") + 0.5;
  const groupIndex = (key) => {
    const idx = groupOrder.indexOf(key);
    return idx === -1 ? unknownGroupOrder : idx;
  };
  const groupPinBucket = (key) => {
    if (prioritizedGroups.has(key)) {
      return 0;
    }
    if (lowPriorityGroups.has(key)) {
      return 2;
    }
    if (key === "search") {
      return 3;
    }
    return 1;
  };
  const maxMatchTier = (group) =>
    group.items.reduce((best, item) => Math.max(best, item.matchTier || 0), 0);

  return Array.from(groupsMap.values()).sort((a, b) => {
    if ((a.key === "search") !== (b.key === "search")) {
      return a.key === "search" ? 1 : -1;
    }

    const aLocked = lockedGroupOrder.has(a.key);
    const bLocked = lockedGroupOrder.has(b.key);

    if (aLocked && bLocked) {
      return lockedGroupOrder.get(a.key) - lockedGroupOrder.get(b.key);
    }
    if (aLocked !== bLocked) {
      return aLocked ? -1 : 1;
    }

    return (
      groupPinBucket(a.key) - groupPinBucket(b.key) ||
      maxMatchTier(b) - maxMatchTier(a) ||
      groupIndex(a.key) - groupIndex(b.key)
    );
  });
}

export async function getSubMenuItems(
  subMenu,
  { query = "", context, owner, signal } = {}
) {
  if (!subMenu || typeof subMenu.getChildren !== "function") {
    return [];
  }

  const effectiveContext = context || (owner ? buildContext(owner) : {});
  const trimmed = query.trim();

  let rawItems;
  try {
    rawItems = await Promise.resolve().then(() =>
      subMenu.getChildren(query, effectiveContext, signal)
    );
  } catch {
    return [];
  }

  if (signal?.aborted || !Array.isArray(rawItems)) {
    return [];
  }

  const formatted = [];
  for (const rawItem of rawItems) {
    const item = sanitizeItem(rawItem);
    if (!item) {
      continue;
    }

    const baseItem = {
      ...item,
      group: item.group || "actions",
      _submenuPick: true,
    };

    if (!trimmed) {
      formatted.push({
        ...baseItem,
        labelSegments: [{ text: baseItem.label || "", match: false }],
      });
      continue;
    }

    const match = scoreCommandItem(baseItem, trimmed);
    if (!match && !baseItem.matchAll) {
      continue;
    }

    formatted.push({
      ...baseItem,
      score:
        baseItem.score ??
        (match ? match.score : 100) + (baseItem.prioritized ? 20 : 0),
      matchTier: match ? effectiveMatchTier(baseItem, match.matchTier) : 1,
      labelSegments: match
        ? highlightSegments(baseItem.label, match.labelRanges)
        : [{ text: baseItem.label || "", match: false }],
    });
  }

  const shouldSort =
    trimmed &&
    formatted.length > 1 &&
    !formatted.every((item) => item.preserveOrder);
  if (shouldSort) {
    formatted.sort((a, b) => (b.score || 0) - (a.score || 0));
  }

  return formatted;
}

export function recordSelection(item, keyValueStore, currentUser = null) {
  if (!item?.id || !keyValueStore) {
    return;
  }

  const store = readRecentsStore(keyValueStore, currentUser);
  const counts = store.counts || {};
  const prev = counts[item.id]?.count || 0;
  const now = Date.now();

  counts[item.id] = {
    count: prev + 1,
    lastUsedAt: now,
  };

  let recents = store.recents || [];
  const safeUrl = sanitizeCommandUrl(item.url);
  const isRecordableRecent =
    !item._async &&
    !item._submenuPick &&
    item.group !== "search" &&
    item.group !== "contextual" &&
    item.group !== "composer" &&
    (Boolean(safeUrl) || typeof item.perform === "function");

  if (isRecordableRecent) {
    recents = [
      {
        id: item.id,
        ...(safeUrl ? { url: safeUrl } : {}),
        lastUsedAt: now,
      },
      ...recents.filter((recent) => {
        if (recent.id === item.id) {
          return false;
        }
        if (safeUrl && recent.url) {
          return normalizeUrl(recent.url) !== normalizeUrl(safeUrl);
        }
        return true;
      }),
    ].slice(0, MAX_RECENT_ITEMS);
  }

  keyValueStore.setObject({
    key: recentsStoreKey(currentUser),
    value: { counts, recents },
  });
}

export function getRecentItems(keyValueStore, currentUser = null) {
  const store = readRecentsStore(keyValueStore, currentUser);
  return (store.recents || [])
    .map((recent) => {
      const safeUrl =
        recent.url != null ? sanitizeCommandUrl(recent.url) : null;
      if (
        recent.url != null
          ? !safeUrl
          : typeof recent.id !== "string" || !recent.id
      ) {
        return null;
      }

      return {
        ...(safeUrl
          ? { ...recent, url: safeUrl }
          : { id: recent.id, lastUsedAt: recent.lastUsedAt }),
        group: "recent",
        modes: ["default"],
      };
    })
    .filter(Boolean);
}

export async function executeItem(
  item,
  { owner, context, newTab = false, onClose } = {}
) {
  if (!item) {
    return;
  }

  const effectiveContext = context || (owner ? buildContext(owner) : null);
  const safeUrl = sanitizeCommandUrl(item.url);
  const safeItem = safeUrl
    ? { ...item, url: safeUrl }
    : { ...item, url: undefined };

  recordSelection(
    safeItem,
    effectiveContext?.keyValueStore || owner?.lookup("service:key-value-store"),
    effectiveContext?.currentUser || owner?.lookup("service:current-user")
  );
  const closePalette =
    onClose || (() => owner?.lookup("service:modal")?.close());

  if (newTab && safeUrl) {
    window.open(safeUrl, "_blank", "noopener");
    closePalette();
    return;
  }

  if (typeof item.perform === "function") {
    // Close the palette first so actions that open another modal aren't dismissed by close().
    closePalette();
    await item.perform(effectiveContext);
    return;
  }

  if (safeUrl) {
    closePalette();
    DiscourseURL.routeTo(safeUrl);
  }
}
