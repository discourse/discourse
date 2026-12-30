let externalProviders = [];
let externalActions = [];
const userLinks = new Map();

/**
 * Registers a command center provider. Replaces any existing provider with the same `id`.
 *
 * Returned items may set `prioritized: true` to lift their group ahead of
 * standard groups and boost their ranking in the current context, set
 * `lowPriority: true` to place a group below standard groups and above the
 * `search` fallback group, set
 * `prefixType` (`"icon" | "emoji" | "image" | "text" | "square"`), `prefixValue`,
 * `prefixColor`, `prefixBadge`, and `prefixActive` for rich prefix rendering,
 * set `badgeCount` and `badgeHighlight` for numeric status badges, and define
 * `children` or `getChildren(query, context, signal)` (plus optional
 * `submenuPlaceholder`) for static or dynamic submenus.
 *
 * @param {object} provider
 * @param {string} provider.id
 * @param {string[]} [provider.modes]
 * @param {number} [provider.priority]
 * @param {(query: string, context: object, signal?: AbortSignal) => Array | Promise<Array>} provider.getItems
 */
export function registerCommandCenterProvider(provider) {
  if (!provider?.id || typeof provider.getItems !== "function") {
    throw new Error(
      "Command center provider requires an `id` and a `getItems` function."
    );
  }

  externalProviders = externalProviders.filter(
    (existing) => existing.id !== provider.id
  );
  externalProviders.push(provider);
}

/**
 * Registers a single static or conditional command center action.
 *
 * @param {object} action
 * @param {string} action.id
 * @param {string} action.label
 */
export function registerCommandCenterAction(action) {
  if (!action?.id || !action?.label) {
    throw new Error("Command center action requires an `id` and `label`.");
  }

  externalActions = externalActions.filter(
    (existing) => existing.id !== action.id
  );
  externalActions.push(action);
}

export function getExternalProviders() {
  return externalProviders;
}

export function getExternalActions() {
  return externalActions;
}

export function registerCommandCenterUserLink(section, link) {
  if (!userLinks.has(section)) {
    userLinks.set(section, []);
  }
  userLinks.get(section).push(link);
}

export function getCommandCenterUserLinks(section) {
  return userLinks.get(section) ?? [];
}

export function resetCommandCenterRegistry() {
  externalProviders = [];
  externalActions = [];
  userLinks.clear();
}
