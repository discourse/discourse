import { waitForPromise } from "@ember/test-waiters";
import lazyComponent from "../../lib/lazy-component.gjs";

let searchUi;
let legacySearchUi;

export function loadSearchUi() {
  return (searchUi ??= waitForPromise(import("./search-ui.js")));
}

export function loadLegacySearchUi() {
  return (legacySearchUi ??= waitForPromise(import("./legacy-search-ui.js")));
}

const fromSearchUi = (name) =>
  lazyComponent(() =>
    loadSearchUi().then((module) => ({ default: module[name] }))
  );

const fromLegacySearchUi = (name) =>
  lazyComponent(() =>
    loadLegacySearchUi().then((module) => ({ default: module[name] }))
  );

export const AiDiscoveriesSearchOptions = fromSearchUi(
  "AiDiscoveriesSearchOptions"
);
export const AiSearchAnswer = fromSearchUi("AiSearchAnswer");
export const AiSearchDiscoveries = fromSearchUi("AiSearchDiscoveries");
export const AiSearchTabs = fromSearchUi("AiSearchTabs");

export const LegacyAiSearchDiscoveries = fromLegacySearchUi(
  "LegacyAiSearchDiscoveries"
);
export const LegacyAiSearchDiscoveriesTooltip = fromLegacySearchUi(
  "LegacyAiSearchDiscoveriesTooltip"
);
