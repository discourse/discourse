import { ADMIN_USER_ROUTES } from "discourse/admin/lib/admin-user-routes";

// While the new admin navigation is on, today's admin list pages are their
// feature tabs and their detail pages (new, edit) live under the tab's URL,
// on routes of their own (U1). Today's routes keep their names and URLs, so
// links and transitions between these pages go through `adminPageRoute`.
// With the navigation off it returns today's route unchanged.
const FEATURE_TAB_ROUTE = "adminFeatures.item.tab";

const FEATURE_ROUTES = {
  "adminCustomizeFormTemplates.index": {
    route: FEATURE_TAB_ROUTE,
    models: ["community", "composer", "form-templates"],
  },
  "adminCustomizeFormTemplates.new": { route: "adminFormTemplateNew" },
  "adminCustomizeFormTemplates.edit": { route: "adminFormTemplateEdit" },
  "adminCustomizeFormTemplates.translations": {
    route: "adminFormTemplateTranslations",
  },
  "adminUserFields.index": {
    route: FEATURE_TAB_ROUTE,
    models: ["members", "user-fields", "user-fields"],
  },
  "adminUserFields.new": { route: "adminUserFieldNew" },
  "adminUserFields.edit": { route: "adminUserFieldEdit" },
  adminPermalinks: {
    route: FEATURE_TAB_ROUTE,
    models: ["site", "tracking-and-seo", "permalinks"],
  },
  "adminPermalinks.index": {
    route: FEATURE_TAB_ROUTE,
    models: ["site", "tracking-and-seo", "permalinks"],
  },
  "adminPermalinks.new": { route: "adminPermalinkNew" },
  "adminPermalinks.edit": { route: "adminPermalink" },
  "adminConfig.flags": {
    route: FEATURE_TAB_ROUTE,
    models: ["moderation", "moderation", "flags"],
  },
  "adminConfig.flags.index": {
    route: FEATURE_TAB_ROUTE,
    models: ["moderation", "moderation", "flags"],
  },
  "adminConfig.flags.new": { route: "adminFlagNew" },
  "adminConfig.flags.edit": { route: "adminFlag" },
  "adminBadges.index": {
    route: FEATURE_TAB_ROUTE,
    models: ["members", "badges", "badges"],
  },
  "adminBadges.show": { route: "adminBadge" },
  "adminBadges.award": { route: "adminBadgeAward" },
  "adminApiKeys.index": {
    route: FEATURE_TAB_ROUTE,
    models: ["developers", "api-keys", "api-keys"],
  },
  "adminApiKeys.new": { route: "adminApiKeyNew" },
  "adminApiKeys.show": { route: "adminApiKey" },
  adminWebHooks: {
    route: FEATURE_TAB_ROUTE,
    models: ["developers", "webhooks", "settings"],
  },
  "adminWebHooks.index": {
    route: FEATURE_TAB_ROUTE,
    models: ["developers", "webhooks", "settings"],
  },
  "adminWebHooks.new": { route: "adminWebHookNew" },
  "adminWebHooks.show": { route: "adminWebHook" },
  "adminWebHooks.edit": { route: "adminWebHookEdit" },
  adminEmbedding: {
    route: FEATURE_TAB_ROUTE,
    models: ["developers", "embed-on-your-site", "hosts"],
  },
  "adminEmbedding.index": {
    route: FEATURE_TAB_ROUTE,
    models: ["developers", "embed-on-your-site", "hosts"],
  },
  "adminEmbedding.new": { route: "adminEmbeddingHostNew" },
  "adminEmbedding.edit": { route: "adminEmbeddingHost" },
  "adminEmojis.index": {
    route: FEATURE_TAB_ROUTE,
    models: ["community", "emoji-and-reactions", "emoji"],
  },
  "adminEmojis.new": { route: "adminEmojiNew" },
  "adminEmojis.import": { route: "adminEmojiImport" },
  adminEmailTemplates: {
    route: FEATURE_TAB_ROUTE,
    models: ["site", "email-settings", "templates"],
  },
  "adminEmailTemplates.edit": { route: "adminEmailTemplateEdit" },
  "adminConfig.colorPalettes": {
    route: FEATURE_TAB_ROUTE,
    models: ["appearance", "branding", "color-palettes"],
  },
  "adminConfig.colorPalettes.index": {
    route: FEATURE_TAB_ROUTE,
    models: ["appearance", "branding", "color-palettes"],
  },
  "adminConfig.colorPalettes.show": { route: "adminColorPalette" },
  "adminSiteText.index": {
    route: FEATURE_TAB_ROUTE,
    models: ["site", "localization", "site-texts"],
  },
  "adminSiteText.edit": { route: "adminSiteTextEdit" },
  adminBotsNew: { route: "adminBotNew" },
  ...ADMIN_USER_ROUTES,
  "adminConfig.mcp.access": {
    route: FEATURE_TAB_ROUTE,
    models: ["developers", "mcp-server", "access"],
  },
  "adminConfig.mcp.access.index": {
    route: FEATURE_TAB_ROUTE,
    models: ["developers", "mcp-server", "access"],
  },
  "adminConfig.mcp.access.new": { route: "adminMcpAccessNew" },
  "adminConfig.mcp.access.edit": { route: "adminMcpAccessEdit" },
  "adminConfig.mcp.clients": {
    route: FEATURE_TAB_ROUTE,
    models: ["developers", "mcp-server", "oauth-clients"],
  },
  "adminConfig.mcp.clients.index": {
    route: FEATURE_TAB_ROUTE,
    models: ["developers", "mcp-server", "oauth-clients"],
  },
  "adminConfig.mcp.clients.new": { route: "adminMcpClientNew" },
  "adminConfig.mcp.clients.show": { route: "adminMcpClient" },
  "adminConfig.mcp.clients.edit": { route: "adminMcpClientEdit" },
  "adminReports.show": { route: "adminReport" },
};

const TODAYS_ROUTES = Object.fromEntries(
  Object.entries(FEATURE_ROUTES)
    .filter(([, { models }]) => !models)
    .map(([today, { route }]) => [route, today])
);

/**
 * Today's route for the page a detail page under a feature tab stands for.
 *
 * @param {string} [detailRoute] - A detail page's route name.
 * @returns {string|undefined}
 */
export function todaysRoute(detailRoute) {
  return TODAYS_ROUTES[detailRoute];
}

/**
 * The route to link to for one of today's admin pages: its page under a
 * feature tab while the new admin navigation is on, else today's.
 *
 * @param {string} routeName - Today's route name.
 * @param {Array} models - Today's route models (dynamic segments).
 * @param {object} siteSettings - The site settings service.
 * @returns {{ route: string, models: Array }}
 */
export function adminPageRoute(routeName, models, siteSettings) {
  const target =
    siteSettings?.admin_new_navigation && FEATURE_ROUTES[routeName];
  if (!target) {
    return { route: routeName, models };
  }
  return { route: target.route, models: [...(target.models ?? []), ...models] };
}

/**
 * Transitions to one of today's admin pages, or to its page under a feature
 * tab while the new admin navigation is on (see `adminPageRoute`).
 *
 * @param {object} router - The router service.
 * @param {object} siteSettings - The site settings service.
 * @param {string} routeName - Today's route name.
 * @param {...*} models - Today's route models.
 */
export function transitionToAdminPage(
  router,
  siteSettings,
  routeName,
  ...models
) {
  const { route, models: targetModels } = adminPageRoute(
    routeName,
    models,
    siteSettings
  );
  return router.transitionTo(route, ...targetModels);
}
