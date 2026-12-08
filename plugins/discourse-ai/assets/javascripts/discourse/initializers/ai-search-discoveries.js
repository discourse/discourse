import { get } from "@ember/object";
import { getOwner } from "@ember/owner";
import { DEFAULT_TYPE_FILTER } from "discourse/components/search-menu";
import { SEARCH_TYPE_DEFAULT } from "discourse/controllers/full-page-search";
import { apiInitializer } from "discourse/lib/api";
import { updateRecentSearches } from "discourse/lib/search";
import { i18n } from "discourse-i18n";
import { contextPlace } from "../lib/ai-search-scope.js";
import { SEARCH_TYPE_ASK_AI } from "../lib/full-page-search-types.js";
import { isScopedSearch } from "../lib/search-discoveries-context.js";
import shortcutLabel from "../lib/shortcut-label.js";

export default apiInitializer((api) => {
  const currentUser = api.getCurrentUser();
  const settings = api.container.lookup("service:site-settings");

  const legacyDiscoveriesAvailable =
    settings.ai_discover_enabled &&
    currentUser?.can_use_ai_discover_agent &&
    currentUser.user_option?.ai_search_discoveries !== false;

  if (settings.ai_discover_enabled && settings.ai_discover_agent) {
    api.addSaveableUserOption("ai_search_discoveries", { page: "interface" });
  }

  if (settings.ai_ask_ai_enabled) {
    // listed as saveable so the preferences page sends it with the rest
    api.addSaveableUserOption("ai_ask_ai_default", { page: "interface" });
  }

  if (!settings.ai_ask_ai_enabled || !currentUser?.can_use_ask_ai) {
    if (legacyDiscoveriesAvailable) {
      initializeLegacyDiscoveries(api);
    }
    return;
  }

  const search = api.container.lookup("service:search");
  const discobotDiscoveries = api.container.lookup(
    "service:discobot-discoveries"
  );

  const asksByDefault = () =>
    Boolean(get(currentUser, "user_option.ai_ask_ai_default"));

  // enter fetches every kind of result at once and opens on the likeliest,
  // so nothing in the menu has to be picked before searching
  const combinedSearch = settings.enable_ai_combined_search;
  const aiSearchSession = api.container.lookup("service:ai-search-session");

  const startCombined = (query, { trigger }) => {
    // the session searches on its own rather than through the menu, which is
    // what would otherwise add the term to recent searches
    updateRecentSearches(currentUser, query);
    // Cancel typeahead before giving the results area to the combined search.
    aiSearchSession.showTopicsInMenu?.({ cancelPendingSearch: true });
    aiSearchSession.start(query, aiSearchSession.contextScope, {
      trigger,
    });
  };

  if (combinedSearch) {
    aiSearchSession.subscribe();

    // the search stays across pages, as the menu's own does
    api.onPageChange(() => {
      aiSearchSession.forgetSearches();
      aiSearchSession.leaveTopicScope(
        contextPlace(search.searchContext)?.key ?? null
      );
    });
  }

  if (!combinedSearch) {
    api.addQuickSearchRandomTip({
      label: shortcutLabel("shift", "enter"),
      get description() {
        return i18n(
          asksByDefault()
            ? "discourse_ai.discobot_discoveries.tip_search"
            : "discourse_ai.discobot_discoveries.tip_ask"
        );
      },
    });
  }

  // Asking is offered on /search the way users and categories are: a type of
  // its own, which owns the results area while it is selected.
  api.addFullPageSearchType(
    "discourse_ai.discobot_discoveries.search_type",
    SEARCH_TYPE_ASK_AI,
    (controller) => {
      controller.setProperties({
        model: { posts: [], topics: [], categories: [], tags: [], users: [] },
        additionalSearchResults: [],
        resultCount: 0,
        searching: false,
        loading: false,
      });

      getOwner(controller)
        .lookup("service:discobot-discoveries")
        .triggerDiscovery(controller.searchTerm?.trim());
    },
    { after: SEARCH_TYPE_DEFAULT }
  );

  // Leading the list when it is what enter runs, so the page opens on the same
  // order the menu offers.
  api.registerValueTransformer("full-page-search-types", ({ value }) => {
    if (!asksByDefault()) {
      return value;
    }

    const ask = value.find(({ id }) => id === SEARCH_TYPE_ASK_AI);
    if (!ask) {
      return value;
    }

    return [ask, ...value.filter((type) => type !== ask)];
  });

  // An answer already on screen is what the reader is looking at, so opening
  // the full page continues it rather than dropping them into an indexed
  // search for the same words.
  api.registerValueTransformer(
    "search-menu-full-search-params",
    ({ value, context }) => {
      if (!offersDiscoveries(context?.location)) {
        return value;
      }

      const query = search.activeGlobalSearchTerm?.trim();
      if (!combinedSearch && query && discobotDiscoveries.lastQuery === query) {
        value.set("search_type", SEARCH_TYPE_ASK_AI);
      }

      return value;
    }
  );

  // the field submits a question rather than a query while asking
  api.registerValueTransformer(
    "full-page-search-button-icon",
    ({ value, context }) =>
      context?.searchType === SEARCH_TYPE_ASK_AI ? "far-discobot" : value
  );

  api.registerValueTransformer(
    "full-page-search-button-label",
    ({ value, context }) =>
      context?.searchType === SEARCH_TYPE_ASK_AI
        ? "discourse_ai.discobot_discoveries.ask_button"
        : value
  );

  // the answer and its sources are the results, so the stock empty state has
  // nothing left to report
  api.registerValueTransformer(
    "full-page-search-no-results-enabled",
    ({ value, context }) =>
      context?.searchType === SEARCH_TYPE_ASK_AI ? false : value
  );

  // Scope used to disqualify the menu entirely, back when it could only be
  // entered from outside. It is one of the inline options now, and picking a
  // wider one releases it, so only the location decides.
  const offersDiscoveries = (location) =>
    ["header", "welcome-banner"].includes(location);

  // Asking is one of the options offered for a typed term rather than a mode,
  // so the placeholder is where the search box says both are available.
  api.registerValueTransformer(
    "search-menu-input-placeholder",
    ({ value, context }) =>
      offersDiscoveries(context?.location)
        ? "discourse_ai.discobot_discoveries.search_placeholder"
        : value
  );

  // the input no longer only searches, so the magnifying glass beside it reads
  // as a claim about what it does; advanced search is still in the field
  api.registerValueTransformer(
    "search-advanced-icon-enabled",
    ({ value, context }) =>
      !combinedSearch && offersDiscoveries(context?.location) ? false : value
  );

  // Once a term has been asked, the indexed results stay behind their option,
  // which reports how many are waiting. They never stack under the answer, not
  // even when it fails to land — the count is the indicator.
  api.registerValueTransformer(
    "search-menu-indexed-results-enabled",
    ({ value, context }) => {
      if (!offersDiscoveries(context?.location)) {
        return value;
      }

      const query = search.activeGlobalSearchTerm?.trim();

      // Once a search runs, the list is the keyword tab on screen, so the
      // answer tab has the menu to itself. Before then it is the menu's own
      // suggestions for what is being typed.
      if (combinedSearch) {
        if (aiSearchSession.isActiveFor(query)) {
          return ["topics", "context"].includes(aiSearchSession.selectedTab);
        }
        return value;
      }

      return !query || discobotDiscoveries.lastQuery !== query;
    }
  );

  // Asked terms live apart from the search log, so the two histories are merged
  // here and each row keeps the icon of the kind of search it repeats.
  api.registerValueTransformer(
    "search-menu-recent-searches",
    ({ value, context }) => {
      if (!offersDiscoveries(context?.location)) {
        return value;
      }

      discobotDiscoveries.loadRecentAsks();

      const merged = [
        ...discobotDiscoveries.recentAsks.map((ask) => ({
          ...ask,
          icon: "far-discobot",
          usage: "recent-ask",
        })),
        ...value,
      ];

      if (!combinedSearch) {
        return merged;
      }

      // Every combined search is logged as a search and may also be an ask,
      // and either row repeats it the same way, so a term is listed once, as
      // its latest use.
      const at = (entry) => Date.parse(entry.at ?? "") || -Infinity;
      const latest = new Map();
      for (const entry of merged) {
        const seen = latest.get(entry.term);
        if (!seen || at(entry) > at(seen)) {
          latest.set(entry.term, entry);
        }
      }
      return [...latest.values()];
    }
  );

  // clearing the search is a fresh start, so the search's results go with it
  api.registerBehaviorTransformer(
    "search-menu-clear-search",
    ({ context, next }) => {
      if (combinedSearch && offersDiscoveries(context?.location)) {
        aiSearchSession.reset();
      }

      return next();
    }
  );

  // clearing the history clears both lists, since they read as one
  api.registerBehaviorTransformer(
    "search-menu-clear-recent-searches",
    ({ context, next }) => {
      if (offersDiscoveries(context?.location)) {
        discobotDiscoveries.clearRecentAsks();
      }

      return next();
    }
  );

  // each remembered item repeats as the kind of search its icon shows
  api.addSearchMenuAssistantSelectCallback((args) => {
    // A remembered search is set rather than typed, so it starts the combined
    // search itself. The term is set without the menu's own search, which would
    // race it, and the scope stays as the reader left it.
    if (
      combinedSearch &&
      ["recent-search", "recent-ask"].includes(args.usage) &&
      args.updatedTerm
    ) {
      search.activeGlobalSearchTerm = args.updatedTerm;
      startCombined(args.updatedTerm.trim(), { trigger: "recent" });
      return false;
    }

    if (args.usage === "recent-search") {
      discobotDiscoveries.dismissDiscovery();
      return true;
    }

    if (args.usage !== "recent-ask") {
      return true;
    }

    args.searchTermChanged(args.updatedTerm);
    discobotDiscoveries.triggerDiscovery(args.updatedTerm);
    return false;
  });

  api.addSearchMenuOnKeyDownCallback((searchTerm, event) => {
    if (!offersDiscoveries(searchTerm?.args?.location)) {
      return true;
    }

    if (event.key === "Enter") {
      const query = search.activeGlobalSearchTerm?.trim();

      if (combinedSearch) {
        if (!event.shiftKey && query) {
          // A search already on screen for this term is not run again, unless
          // its answer broke down or it was made somewhere else. Enter on it
          // opens the full page instead, as a second enter does in the menu,
          // whose own handling is skipped because the menu never saw the first.
          if (
            aiSearchSession.isActiveFor(query) &&
            !aiSearchSession.answerErrored &&
            aiSearchSession.searchedFrom(aiSearchSession.contextScope?.key)
          ) {
            searchTerm.args.fullSearch();
            searchTerm.args.closeSearchMenu();
          } else {
            startCombined(query, { trigger: "enter" });
          }
          return false;
        }
        aiSearchSession.reset();
        return true;
      }

      const enterAsks = !search.inTopicContext && asksByDefault();
      if (
        enterAsks &&
        !event.shiftKey &&
        query &&
        (searchTerm.args.typeFilter !== DEFAULT_TYPE_FILTER ||
          discobotDiscoveries.lastQuery === query)
      ) {
        searchTerm.args.fullSearch();
        searchTerm.args.closeSearchMenu();
        return false;
      }

      if (event.shiftKey !== enterAsks && query) {
        // asking honours no scope, so picking it leaves any behind
        searchTerm.args.clearTopicContext();
        searchTerm.args.clearPMInboxContext();
        discobotDiscoveries.triggerDiscovery(query);
        return false;
      }

      discobotDiscoveries.dismissDiscovery();
      return true;
    }

    // An answer belongs to the submission that asked for it, not to the text.
    // Dropping it the moment the box stops matching is what stops it coming
    // back when the same term is typed a second time, since by then the answer
    // it would be matched against is already gone.
    if (
      !combinedSearch &&
      discobotDiscoveries.lastQuery &&
      discobotDiscoveries.lastQuery !== search.activeGlobalSearchTerm?.trim()
    ) {
      discobotDiscoveries.dismissDiscovery();
    }

    return true;
  });

  api.registerValueTransformer(
    "search-menu-input-wrapper-classes",
    ({ value, context }) =>
      offersDiscoveries(context?.location) ? [...value, "--with-ask-ai"] : value
  );

  // the options row always shows which scope is selected
  api.registerValueTransformer(
    "search-menu-search-context-enabled",
    ({ value, context }) =>
      !combinedSearch && offersDiscoveries(context?.location) ? false : value
  );

  // advanced search is offered in the options row instead
  api.registerValueTransformer(
    "search-menu-advanced-button-enabled",
    ({ value, context }) =>
      !combinedSearch && offersDiscoveries(context?.location) ? false : value
  );

  // the menu offers every way to resolve the term as options of its own, or
  // with combined search, enter resolves it every way at once
  api.registerValueTransformer(
    "search-menu-search-shortcuts-enabled",
    ({ value, context }) =>
      offersDiscoveries(context?.location) ? false : value
  );
});

function initializeLegacyDiscoveries(api) {
  const legacyDiscoveries = api.container.lookup(
    "service:legacy-discobot-discoveries"
  );
  const search = api.container.lookup("service:search");

  api.addSearchMenuOnKeyDownCallback((searchMenu, event) => {
    if (!searchMenu) {
      return;
    }

    const query = searchMenu.search.activeGlobalSearchTerm;
    if (
      isScopedSearch(searchMenu.search) ||
      legacyDiscoveries.lastQuery === query
    ) {
      return true;
    }

    if (event.key === "Enter" && query?.length > 0) {
      legacyDiscoveries.triggerDiscovery(query);
    }

    return true;
  });

  api.addSearchMenuAssistantSelectCallback((args) => {
    if (
      args.updatedTerm === legacyDiscoveries.lastQuery &&
      legacyDiscoveries.discovery
    ) {
      return true;
    }

    if (isScopedSearch(search)) {
      return true;
    }

    if (args.updatedTerm) {
      legacyDiscoveries.triggerDiscovery(args.updatedTerm);
    }

    return true;
  });
}
