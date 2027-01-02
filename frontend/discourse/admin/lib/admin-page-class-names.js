import { dasherize } from "@ember/string";

const UNNAMED = ["admin", "application", "index", "loading", "show"];

// Detail pages sit under their feature's URL instead of their list's route,
// whose classes they keep.
const DETAIL_PAGES = {
  "admin-api admin-api-keys": ["adminApiKey", "adminApiKeyNew"],
  "admin-api admin-web-hooks": [
    "adminWebHook",
    "adminWebHookEdit",
    "adminWebHookNew",
  ],
  "admin-badges": ["adminBadge", "adminBadgeAward"],
  "admin-config admin-emojis": ["adminEmojiImport", "adminEmojiNew"],
  "admin-config admin-permalinks": ["adminPermalink", "adminPermalinkNew"],
  "admin-config admin-user-fields": ["adminUserFieldEdit", "adminUserFieldNew"],
  "admin-config color-palettes": ["adminColorPalette"],
  "admin-config flags": ["adminFlag", "adminFlagNew"],
  "admin-config mcp access": ["adminMcpAccessEdit", "adminMcpAccessNew"],
  "admin-config mcp clients": [
    "adminMcpClient",
    "adminMcpClientEdit",
    "adminMcpClientNew",
  ],
  "admin-customize": ["adminCustomizeThemes"],
  "admin-customize admin-customize-form-templates": [
    "adminFormTemplateEdit",
    "adminFormTemplateNew",
    "adminFormTemplateTranslations",
  ],
  "admin-customize admin-embedding": [
    "adminEmbeddingHost",
    "adminEmbeddingHostNew",
  ],
  "admin-customize admin-site-text": ["adminSiteTextEdit"],
  "admin-email admin-email-templates": ["adminEmailTemplateEdit"],
  "admin-reports": ["adminReport"],
  "admin-users": ["adminUser"],
};

/**
 * The classes an admin page's styles are scoped to, from its route's names
 * (`adminUsers`, `adminUsersList`, `show`: `admin-users admin-users-list`).
 *
 * @param {Array<string>} [segments] route names, outermost first
 * @returns {Array<string>|undefined}
 */
export function pageClassNames(segments) {
  const names = segments?.filter((segment) => !UNNAMED.includes(segment));
  const [listClasses] =
    Object.entries(DETAIL_PAGES).find(([, pages]) =>
      pages.includes(names?.[0])
    ) ?? [];
  return (
    names && [
      ...(listClasses?.split(" ") ?? []),
      ...names.map((name) => dasherize(name)),
    ]
  );
}

/**
 * The classes of the page at `route`, for showing it somewhere else.
 *
 * @param {Object} router the router service
 * @param {string} [route]
 * @param {Array} [models]
 * @returns {Array<string>}
 */
export function pageClassNamesFor(router, route, models = []) {
  const segments = [];
  let info = route && router.recognize(router.urlFor(route, ...models));
  for (; info; info = info.parent) {
    segments.unshift(info.localName);
  }
  return pageClassNames(segments);
}
