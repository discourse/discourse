// The app's copy of config/admin_redirects.yml. Change both;
// spec/lib/admin_redirects_spec.rb checks they match.
export default [
  {
    from: "/admin/site_settings",
    to: "/admin/all-settings",
    filter_words: { dependsOn: "depends_on:" },
  },
  {
    from: "/admin/site_settings/category/all_results",
    to: "/admin/all-settings",
    filter_words: { dependsOn: "depends_on:" },
  },
  {
    from: "/admin/site_settings/category/:category_id",
    to: "/admin/all-settings?filter=category::category_id",
    filter_words: { dependsOn: "depends_on:" },
  },
  {
    from: "/admin/customize/watched_words/action/require_approval",
    to: "/admin/features/moderation/watched-words/require-approval",
  },
  {
    from: "/admin/customize/watched_words/action/:action_id",
    to: "/admin/features/moderation/watched-words/:action_id",
  },
  {
    from: "/admin/users/list/active",
    to: "/admin/features/members/users/all-users",
  },
  {
    from: "/admin/users/list/:filter",
    to: "/admin/features/members/users/all-users?list=:filter",
  },
  {
    from: "/admin/users/bots/new",
    to: "/admin/features/members/users/all-users/bots/new",
  },
  {
    from: "/admin/users/:user_id/:username",
    to: "/admin/features/members/users/all-users/:user_id/:username",
  },
  {
    from: "/admin/users/:user_id/:username/badges",
    to: "/admin/features/members/users/all-users/:user_id/:username/badges",
  },
  {
    from: "/admin/users/:user_id/:username/tl3_requirements",
    to: "/admin/features/members/users/all-users/:user_id/:username/tl3_requirements",
  },
  { from: "/admin/search", to: "/admin/all-settings" },
  {
    from: "/admin/features/login-and-security/login-and-authentication",
    to: "/admin/features/login-and-authentication",
  },
  {
    from: "/admin/features/login-and-security/login-and-authentication/discourse-id",
    to: "/admin/features/login-and-authentication/discourse-id",
  },
  {
    from: "/admin/features/login-and-security/login-and-authentication/discourseconnect",
    to: "/admin/features/login-and-authentication/single-sign-on/discourseconnect",
  },
  {
    from: "/admin/features/login-and-security/login-and-authentication/sign-up-and-login",
    to: "/admin/features/login-and-authentication/sign-up-and-login",
  },
  {
    from: "/admin/features/login-and-security/login-and-authentication/social-logins",
    to: "/admin/features/login-and-authentication/social-login",
  },
  {
    from: "/admin/features/login-and-security/login-providers",
    to: "/admin/features/login-and-authentication/single-sign-on",
  },
  {
    from: "/admin/features/people/users/user-fields",
    to: "/admin/features/members/user-fields",
  },
  {
    from: "/admin/features/login-and-security",
    to: "/admin/features/login-and-authentication",
  },
  {
    from: "/admin/features/appearance/navigation",
    to: "/admin/features/appearance/interface-and-layout/navigation",
  },
  {
    from: "/admin/features/appearance/navigation/:tab_id",
    to: "/admin/features/appearance/interface-and-layout/navigation",
  },
  {
    from: "/admin/features/appearance/welcome-banner",
    to: "/admin/features/appearance/interface-and-layout/welcome-banner",
  },
  {
    from: "/admin/features/appearance/welcome-banner/:tab_id",
    to: "/admin/features/appearance/interface-and-layout/welcome-banner",
  },
  {
    from: "/admin/features/your-site/setup-wizard/design-wizard",
    to: "/admin/features/appearance/setup-wizard",
  },
  {
    from: "/admin/customize/email_style/html",
    to: "/admin/features/site/email-settings/appearance",
  },
  {
    from: "/admin/customize/email_style/:field_name",
    to: "/admin/features/site/email-settings/appearance?field=:field_name",
  },
  {
    from: "/admin/config/category-management/all",
    to: "/admin/features/spaces/discussion/categories",
  },
  {
    from: "/admin/dashboard",
    to: "/admin/features/analytics/dashboard/highlights",
  },
  { from: "/admin/api", to: "/admin/features/developers/api-keys/api-keys" },
  {
    from: "/admin/api/keys",
    to: "/admin/features/developers/api-keys/api-keys",
  },
  {
    from: "/admin/api/keys/settings",
    to: "/admin/features/developers/api-keys/settings",
  },
  {
    from: "/admin/api/web_hooks",
    to: "/admin/features/developers/webhooks/settings",
  },
  {
    from: "/admin/api/keys/new",
    to: "/admin/features/developers/api-keys/api-keys/new",
  },
  {
    from: "/admin/api/keys/:api_key_id",
    to: "/admin/features/developers/api-keys/api-keys/:api_key_id",
  },
  {
    from: "/admin/api/web_hooks/new",
    to: "/admin/features/developers/webhooks/settings/new",
  },
  {
    from: "/admin/api/web_hooks/:web_hook_id",
    to: "/admin/features/developers/webhooks/settings/:web_hook_id",
  },
  {
    from: "/admin/api/web_hooks/:web_hook_id/edit",
    to: "/admin/features/developers/webhooks/settings/:web_hook_id/edit",
  },
  { from: "/admin/backups", to: "/admin/features/advanced/backups/backups" },
  { from: "/admin/backups/logs", to: "/admin/features/advanced/backups/logs" },
  {
    from: "/admin/backups/settings",
    to: "/admin/features/advanced/backups/settings",
  },
  { from: "/admin/badges", to: "/admin/features/members/badges/badges" },
  {
    from: "/admin/badges/settings",
    to: "/admin/features/members/badges/settings",
  },
  {
    from: "/admin/badges/award/:badge_id",
    to: "/admin/features/members/badges/badges/:badge_id/award",
  },
  {
    from: "/admin/badges/:badge_id",
    to: "/admin/features/members/badges/badges/:badge_id",
  },
  {
    from: "/admin/config/about",
    to: "/admin/features/site/about-your-site/community",
  },
  {
    from: "/admin/config/analytics-and-seo",
    to: "/admin/features/site/tracking-and-seo/analytics",
  },
  {
    from: "/admin/config/category-management",
    to: "/admin/features/spaces/discussion/categories",
  },
  {
    from: "/admin/config/category-management/settings",
    to: "/admin/features/spaces/discussion/categories",
  },
  {
    from: "/admin/config/category-management/:category_type_id",
    to: "/admin/features/spaces/discussion/categories?type=:category_type_id",
  },
  {
    from: "/admin/config/colors",
    to: "/admin/features/appearance/branding/color-palettes",
  },
  {
    from: "/admin/config/colors/:palette_id",
    to: "/admin/features/appearance/branding/color-palettes/:palette_id",
  },
  {
    from: "/admin/config/content",
    to: "/admin/features/spaces/discussion/categories",
  },
  {
    from: "/admin/config/content/posts-and-topics",
    to: "/admin/features/spaces/discussion/posting",
  },
  {
    from: "/admin/config/content/settings",
    to: "/admin/features/spaces/discussion/posting",
  },
  {
    from: "/admin/config/content/sharing",
    to: "/admin/features/spaces/discussion/posting",
  },
  {
    from: "/admin/config/content/stats-and-thresholds",
    to: "/admin/features/spaces/discussion/posting",
  },
  {
    from: "/admin/config/customize",
    to: "/admin/features/appearance/themes-and-components/themes",
  },
  {
    from: "/admin/config/customize/components",
    to: "/admin/features/appearance/themes-and-components/components",
  },
  {
    from: "/admin/config/customize/theme-site-settings",
    to: "/admin/features/appearance/themes-and-components/theme-site-settings",
  },
  {
    from: "/admin/config/customize/themes",
    to: "/admin/features/appearance/themes-and-components/themes",
  },
  { from: "/admin/config/developer", to: "/admin/features/developers/debug" },
  {
    from: "/admin/features/developers/developer",
    to: "/admin/features/developers/debug",
  },
  {
    from: "/admin/features/developers/developer/:tab",
    to: "/admin/features/developers/debug",
  },
  {
    from: "/admin/config/emoji",
    to: "/admin/features/community/emoji-and-reactions/emoji",
  },
  {
    from: "/admin/config/emoji/settings",
    to: "/admin/features/community/emoji-and-reactions/emoji",
  },
  {
    from: "/admin/config/emoji/new",
    to: "/admin/features/community/emoji-and-reactions/emoji/new",
  },
  {
    from: "/admin/config/emoji/import",
    to: "/admin/features/community/emoji-and-reactions/emoji/import",
  },
  {
    from: "/admin/config/experimental",
    to: "/admin/features/site/updates/experimental",
  },
  {
    from: "/admin/config/files",
    to: "/admin/features/community/uploads-and-previews/files",
  },
  {
    from: "/admin/config/flags",
    to: "/admin/features/moderation/moderation/flags",
  },
  {
    from: "/admin/config/flags/settings",
    to: "/admin/features/moderation/moderation/settings",
  },
  {
    from: "/admin/config/flags/new",
    to: "/admin/features/moderation/moderation/flags/new",
  },
  {
    from: "/admin/config/flags/:flag_id",
    to: "/admin/features/moderation/moderation/flags/:flag_id",
  },
  {
    from: "/admin/config/fonts",
    to: "/admin/features/appearance/branding/fonts",
  },
  {
    from: "/admin/config/gifs",
    to: "/admin/features/community/emoji-and-reactions/gifs",
  },
  {
    from: "/admin/config/group-permissions",
    to: "/admin/features/members/groups/group-permissions",
  },
  {
    from: "/admin/config/interface",
    to: "/admin/features/appearance/interface-and-layout/settings",
  },
  {
    from: "/admin/config/legal",
    to: "/admin/features/site/about-your-site/legal",
  },
  {
    from: "/admin/config/localization",
    to: "/admin/features/site/localization/languages",
  },
  {
    from: "/admin/config/login-and-authentication",
    to: "/admin/features/login-and-authentication/sign-up-and-login/settings",
  },
  {
    from: "/admin/config/login-and-authentication/authenticators",
    to: "/admin/features/login-and-authentication/social-login",
  },
  {
    from: "/admin/config/login-and-authentication/discourse-id",
    to: "/admin/features/login-and-authentication/discourse-id/settings",
  },
  {
    from: "/admin/config/login-and-authentication/discourseconnect",
    to: "/admin/features/login-and-authentication/single-sign-on/discourseconnect",
  },
  {
    from: "/admin/config/logo",
    to: "/admin/features/appearance/branding/logo",
  },
  {
    from: "/admin/config/mcp",
    to: "/admin/features/developers/mcp-server/overview",
  },
  {
    from: "/admin/config/mcp/access",
    to: "/admin/features/developers/mcp-server/access",
  },
  {
    from: "/admin/config/mcp/activity",
    to: "/admin/features/developers/mcp-server/activity",
  },
  {
    from: "/admin/config/mcp/authorizations",
    to: "/admin/features/developers/mcp-server/authorizations",
  },
  {
    from: "/admin/config/mcp/capabilities",
    to: "/admin/features/developers/mcp-server/capabilities",
  },
  {
    from: "/admin/config/mcp/clients",
    to: "/admin/features/developers/mcp-server/oauth-clients",
  },
  {
    from: "/admin/config/mcp/settings",
    to: "/admin/features/developers/mcp-server/settings",
  },
  {
    from: "/admin/config/mcp/access/new",
    to: "/admin/features/developers/mcp-server/access/new",
  },
  {
    from: "/admin/config/mcp/access/:group_id/edit",
    to: "/admin/features/developers/mcp-server/access/:group_id/edit",
  },
  {
    from: "/admin/config/mcp/clients/new",
    to: "/admin/features/developers/mcp-server/oauth-clients/new",
  },
  {
    from: "/admin/config/mcp/clients/:id",
    to: "/admin/features/developers/mcp-server/oauth-clients/:id",
  },
  {
    from: "/admin/config/mcp/clients/:id/edit",
    to: "/admin/features/developers/mcp-server/oauth-clients/:id/edit",
  },
  {
    from: "/admin/config/navigation",
    to: "/admin/features/appearance/interface-and-layout/navigation",
  },
  {
    from: "/admin/config/notifications",
    to: "/admin/features/site/notifications/settings",
  },
  {
    from: "/admin/config/onebox",
    to: "/admin/features/community/uploads-and-previews/onebox",
  },
  {
    from: "/admin/config/permalinks",
    to: "/admin/features/site/tracking-and-seo/permalinks",
  },
  {
    from: "/admin/config/permalinks/settings",
    to: "/admin/features/site/tracking-and-seo/permalinks",
  },
  {
    from: "/admin/config/permalinks/new",
    to: "/admin/features/site/tracking-and-seo/permalinks/new",
  },
  {
    from: "/admin/config/permalinks/:permalink_id",
    to: "/admin/features/site/tracking-and-seo/permalinks/:permalink_id",
  },
  {
    from: "/admin/config/rate-limits",
    to: "/admin/features/developers/rate-limits/settings",
  },
  { from: "/admin/config/search", to: "/admin/features/site/search/settings" },
  {
    from: "/admin/config/security",
    to: "/admin/features/site/security/settings",
  },
  {
    from: "/admin/config/site-admin",
    to: "/admin/features/site/about-your-site/site-admin",
  },
  {
    from: "/admin/config/spam",
    to: "/admin/features/moderation/spam/settings",
  },
  {
    from: "/admin/config/trust-levels",
    to: "/admin/features/moderation/trust-levels/settings",
  },
  {
    from: "/admin/config/upcoming-changes",
    to: "/admin/features/site/updates/upcoming-changes",
  },
  {
    from: "/admin/config/user-defaults",
    to: "/admin/features/site/user-defaults/settings",
  },
  {
    from: "/admin/config/user-fields",
    to: "/admin/features/members/user-fields/user-fields",
  },
  {
    from: "/admin/config/user-fields/new",
    to: "/admin/features/members/user-fields/user-fields/new",
  },
  {
    from: "/admin/config/user-fields/:id/edit",
    to: "/admin/features/members/user-fields/user-fields/:id/edit",
  },
  {
    from: "/admin/config/welcome-banner",
    to: "/admin/features/appearance/interface-and-layout/welcome-banner",
  },
  {
    from: "/admin/customize",
    to: "/admin/features/appearance/themes-and-components/themes",
  },
  {
    from: "/admin/customize/colors",
    to: "/admin/features/appearance/branding/color-palettes",
  },
  {
    from: "/admin/customize/colors/:palette_id",
    to: "/admin/features/appearance/branding/color-palettes/:palette_id",
  },
  {
    from: "/admin/customize/email_style",
    to: "/admin/features/site/email-settings/appearance",
  },
  {
    from: "/admin/customize/embedding",
    to: "/admin/features/developers/embed-on-your-site/hosts",
  },
  {
    from: "/admin/customize/embedding/crawlers",
    to: "/admin/features/developers/embed-on-your-site/crawlers",
  },
  {
    from: "/admin/customize/embedding/posts_and_topics",
    to: "/admin/features/developers/embed-on-your-site/posts-and-topics",
  },
  {
    from: "/admin/customize/embedding/settings",
    to: "/admin/features/developers/embed-on-your-site/settings",
  },
  {
    from: "/admin/customize/embedding/new",
    to: "/admin/features/developers/embed-on-your-site/hosts/new",
  },
  {
    from: "/admin/customize/embedding/:id",
    to: "/admin/features/developers/embed-on-your-site/hosts/:id",
  },
  {
    from: "/admin/customize/form-templates",
    to: "/admin/features/community/composer/form-templates",
  },
  {
    from: "/admin/customize/form-templates/new",
    to: "/admin/features/community/composer/form-templates/new",
  },
  {
    from: "/admin/customize/form-templates/:id",
    to: "/admin/features/community/composer/form-templates/:id",
  },
  {
    from: "/admin/customize/form-templates/:id/translations",
    to: "/admin/features/community/composer/form-templates/:id/translations",
  },
  {
    from: "/admin/customize/robots",
    to: "/admin/features/site/tracking-and-seo/robots-txt",
  },
  {
    from: "/admin/customize/site_texts",
    to: "/admin/features/site/localization/site-texts",
  },
  {
    from: "/admin/customize/site_texts/:id",
    to: "/admin/features/site/localization/site-texts/:id",
  },
  {
    from: "/admin/customize/watched_words",
    to: "/admin/features/moderation/watched-words/block",
  },
  { from: "/admin/email", to: "/admin/features/site/email-settings/settings" },
  { from: "/admin/email-logs", to: "/admin/features/advanced/email-logs/sent" },
  {
    from: "/admin/email-logs/bounced",
    to: "/admin/features/advanced/email-logs/bounced",
  },
  {
    from: "/admin/email-logs/received",
    to: "/admin/features/advanced/email-logs/received",
  },
  {
    from: "/admin/email-logs/rejected",
    to: "/admin/features/advanced/email-logs/rejected",
  },
  {
    from: "/admin/email-logs/skipped",
    to: "/admin/features/advanced/email-logs/skipped",
  },
  {
    from: "/admin/email/advanced-test",
    to: "/admin/features/site/email-settings/advanced-test",
  },
  {
    from: "/admin/email/preview",
    to: "/admin/features/site/email-settings/preview",
  },
  {
    from: "/admin/email/preview-digest",
    to: "/admin/features/site/email-settings/preview",
  },
  {
    from: "/admin/email/server-settings",
    to: "/admin/features/site/email-settings/server",
  },
  {
    from: "/admin/email/templates",
    to: "/admin/features/site/email-settings/templates",
  },
  {
    from: "/admin/email/templates/:id",
    to: "/admin/features/site/email-settings/templates/:id",
  },
  { from: "/admin/groups", to: "/admin/features/members/groups/all-groups" },
  {
    from: "/admin/groups/settings",
    to: "/admin/features/members/groups/settings",
  },
  {
    from: "/admin/logs",
    to: "/admin/features/moderation/logs-and-screening/staff-actions",
  },
  {
    from: "/admin/logs/screened_emails",
    to: "/admin/features/moderation/logs-and-screening/screened-emails",
  },
  {
    from: "/admin/logs/screened_ip_addresses",
    to: "/admin/features/moderation/logs-and-screening/screened-ips",
  },
  {
    from: "/admin/logs/screened_urls",
    to: "/admin/features/moderation/logs-and-screening/screened-urls",
  },
  {
    from: "/admin/logs/search_logs",
    to: "/admin/features/moderation/logs-and-screening/search-logs",
  },
  {
    from: "/admin/logs/staff_action_logs",
    to: "/admin/features/moderation/logs-and-screening/staff-actions",
  },
  { from: "/admin/plugins", to: "/admin/features/advanced/plugins/settings" },
  {
    from: "/admin/problem-checks",
    to: "/admin/features/advanced/problem-checks/checks",
  },
  { from: "/admin/reports", to: "/admin/features/analytics/reports/reports" },
  {
    from: "/admin/reports/dashboard-settings",
    to: "/admin/all-settings?filter=site_traffic_explorer_event_limit",
  },
  {
    from: "/admin/features/analytics/reports/settings",
    to: "/admin/all-settings?filter=site_traffic_explorer_event_limit",
  },
  {
    from: "/admin/reports/:type",
    to: "/admin/features/analytics/reports/reports/:type",
  },
  { from: "/admin/users", to: "/admin/features/members/users/all-users" },
  { from: "/admin/users/list", to: "/admin/features/members/users/all-users" },
  {
    from: "/admin/users/settings",
    to: "/admin/features/members/users/settings",
  },
  { from: "/admin/whats-new", to: "/admin/features/site/updates/what-s-new" },
  {
    from: "/admin/users/list/new",
    to: "/admin/features/members/users/all-users?list=new",
  },
  {
    from: "/admin/users/list/staff",
    to: "/admin/features/members/users/all-users?list=staff",
  },
  {
    from: "/admin/users/list/suspended",
    to: "/admin/features/members/users/all-users?list=suspended",
  },
  {
    from: "/admin/users/list/silenced",
    to: "/admin/features/members/users/all-users?list=silenced",
  },
  {
    from: "/admin/users/list/bots",
    to: "/admin/features/members/users/all-users?list=bots",
  },
  {
    from: "/admin/customize/themes",
    to: "/admin/features/appearance/themes-and-components/themes",
  },
  {
    from: "/admin/customize/components",
    to: "/admin/features/appearance/themes-and-components/components",
  },
  {
    from: "/admin/customize/themes/:theme_id",
    to: "/admin/features/appearance/themes-and-components/themes/:theme_id",
  },
  {
    from: "/admin/customize/themes/:theme_id/schema/:setting_name",
    to: "/admin/features/appearance/themes-and-components/themes/:theme_id/schema/:setting_name",
  },
  {
    from: "/admin/customize/themes/:theme_id/:target/:field_name/edit",
    to: "/admin/features/appearance/themes-and-components/themes/:theme_id/:target/:field_name/edit",
  },
  {
    from: "/admin/customize/components/:theme_id",
    to: "/admin/features/appearance/themes-and-components/themes/:theme_id",
  },
  {
    from: "/admin/customize/components/:theme_id/schema/:setting_name",
    to: "/admin/features/appearance/themes-and-components/themes/:theme_id/schema/:setting_name",
  },
  {
    from: "/admin/customize/components/:theme_id/:target/:field_name/edit",
    to: "/admin/features/appearance/themes-and-components/themes/:theme_id/:target/:field_name/edit",
  },
  { from: "/admin/features/your-site", to: "/admin/features/site" },
  {
    from: "/admin/features/your-site/about-your-site",
    to: "/admin/features/site/about-your-site",
  },
  {
    from: "/admin/features/your-site/about-your-site/general",
    to: "/admin/features/site/about-your-site/community",
  },
  {
    from: "/admin/features/site/about-your-site/general",
    to: "/admin/features/site/about-your-site/community",
  },
  {
    from: "/admin/features/your-site/about-your-site/legal",
    to: "/admin/features/site/about-your-site/legal",
  },
  {
    from: "/admin/features/your-site/about-your-site/site-admin",
    to: "/admin/features/site/about-your-site/site-admin",
  },
  {
    from: "/admin/features/your-site/setup-wizard",
    to: "/admin/features/appearance/setup-wizard",
  },
  {
    from: "/admin/features/your-site/setup-wizard/setup-wizard",
    to: "/admin/features/appearance/setup-wizard/setup-wizard",
  },
  {
    from: "/admin/features/your-site/manage-account",
    to: "/admin/features/site/manage-account",
  },
  {
    from: "/admin/features/your-site/support",
    to: "/admin/features/site/support",
  },
  {
    from: "/admin/features/your-site/updates",
    to: "/admin/features/site/updates",
  },
  {
    from: "/admin/features/your-site/updates/what-s-new",
    to: "/admin/features/site/updates/what-s-new",
  },
  {
    from: "/admin/features/your-site/updates/upcoming-changes",
    to: "/admin/features/site/updates/upcoming-changes",
  },
  {
    from: "/admin/features/your-site/updates/experimental",
    to: "/admin/features/site/updates/experimental",
  },
  {
    from: "/admin/features/your-site/email-settings",
    to: "/admin/features/site/email-settings",
  },
  {
    from: "/admin/features/your-site/email-settings/settings",
    to: "/admin/features/site/email-settings/settings",
  },
  {
    from: "/admin/features/your-site/email-settings/server",
    to: "/admin/features/site/email-settings/server",
  },
  {
    from: "/admin/features/your-site/email-settings/incoming",
    to: "/admin/features/site/email-settings/incoming",
  },
  {
    from: "/admin/features/your-site/email-settings/appearance",
    to: "/admin/features/site/email-settings/appearance",
  },
  {
    from: "/admin/features/your-site/email-settings/templates",
    to: "/admin/features/site/email-settings/templates",
  },
  {
    from: "/admin/features/your-site/email-settings/preview",
    to: "/admin/features/site/email-settings/preview",
  },
  {
    from: "/admin/features/your-site/email-settings/advanced-test",
    to: "/admin/features/site/email-settings/advanced-test",
  },
  { from: "/admin/features/talk-together", to: "/admin/features/spaces" },
  {
    from: "/admin/features/talk-together/discussion",
    to: "/admin/features/spaces/discussion",
  },
  {
    from: "/admin/features/talk-together/discussion/posting",
    to: "/admin/features/spaces/discussion/posting",
  },
  {
    from: "/admin/features/talk-together/discussion/categories",
    to: "/admin/features/spaces/discussion/categories",
  },
  {
    from: "/admin/features/talk-together/discussion/tags",
    to: "/admin/features/spaces/discussion/tags",
  },
  {
    from: "/admin/features/organize-and-publish",
    to: "/admin/features/spaces",
  },
  {
    from: "/admin/features/organize-and-publish/tracking-and-seo",
    to: "/admin/features/site/tracking-and-seo",
  },
  {
    from: "/admin/features/organize-and-publish/tracking-and-seo/analytics",
    to: "/admin/features/site/tracking-and-seo/analytics",
  },
  {
    from: "/admin/features/organize-and-publish/tracking-and-seo/search-engines",
    to: "/admin/features/site/tracking-and-seo/search-engines",
  },
  {
    from: "/admin/features/organize-and-publish/tracking-and-seo/crawlers",
    to: "/admin/features/site/tracking-and-seo/crawlers",
  },
  {
    from: "/admin/features/organize-and-publish/tracking-and-seo/permalinks",
    to: "/admin/features/site/tracking-and-seo/permalinks",
  },
  {
    from: "/admin/features/organize-and-publish/tracking-and-seo/robots-txt",
    to: "/admin/features/site/tracking-and-seo/robots-txt",
  },
  { from: "/admin/features/collaborate", to: "/admin/features/community" },
  { from: "/admin/features/member-experience", to: "/admin/features/site" },
  {
    from: "/admin/features/member-experience/notifications",
    to: "/admin/features/site/notifications",
  },
  {
    from: "/admin/features/member-experience/notifications/settings",
    to: "/admin/features/site/notifications/settings",
  },
  {
    from: "/admin/features/member-experience/user-defaults",
    to: "/admin/features/site/user-defaults",
  },
  {
    from: "/admin/features/member-experience/user-defaults/settings",
    to: "/admin/features/site/user-defaults/settings",
  },
  {
    from: "/admin/features/member-experience/localization",
    to: "/admin/features/site/localization",
  },
  {
    from: "/admin/features/member-experience/localization/languages",
    to: "/admin/features/site/localization/languages",
  },
  {
    from: "/admin/features/member-experience/localization/site-texts",
    to: "/admin/features/site/localization/site-texts",
  },
  {
    from: "/admin/features/member-experience/search",
    to: "/admin/features/site/search",
  },
  {
    from: "/admin/features/member-experience/search/settings",
    to: "/admin/features/site/search/settings",
  },
  { from: "/admin/features/writing", to: "/admin/features/community" },
  {
    from: "/admin/features/writing/composer",
    to: "/admin/features/community/composer",
  },
  {
    from: "/admin/features/writing/composer/formatting",
    to: "/admin/features/community/composer/formatting",
  },
  {
    from: "/admin/features/writing/composer/form-templates",
    to: "/admin/features/community/composer/form-templates",
  },
  {
    from: "/admin/features/writing/emoji-and-reactions",
    to: "/admin/features/community/emoji-and-reactions",
  },
  {
    from: "/admin/features/writing/emoji-and-reactions/emoji",
    to: "/admin/features/community/emoji-and-reactions/emoji",
  },
  {
    from: "/admin/features/writing/emoji-and-reactions/gifs",
    to: "/admin/features/community/emoji-and-reactions/gifs",
  },
  {
    from: "/admin/features/writing/uploads-and-previews",
    to: "/admin/features/community/uploads-and-previews",
  },
  {
    from: "/admin/features/writing/uploads-and-previews/files",
    to: "/admin/features/community/uploads-and-previews/files",
  },
  {
    from: "/admin/features/writing/uploads-and-previews/onebox",
    to: "/admin/features/community/uploads-and-previews/onebox",
  },
  { from: "/admin/features/recognition", to: "/admin/features/members" },
  {
    from: "/admin/features/recognition/badges",
    to: "/admin/features/members/badges",
  },
  {
    from: "/admin/features/recognition/badges/badges",
    to: "/admin/features/members/badges/badges",
  },
  {
    from: "/admin/features/recognition/badges/settings",
    to: "/admin/features/members/badges/settings",
  },
  { from: "/admin/features/people", to: "/admin/features/members" },
  { from: "/admin/features/people/users", to: "/admin/features/members/users" },
  {
    from: "/admin/features/people/users/all-users",
    to: "/admin/features/members/users/all-users",
  },
  {
    from: "/admin/features/people/users/settings",
    to: "/admin/features/members/users/settings",
  },
  {
    from: "/admin/features/people/groups",
    to: "/admin/features/members/groups",
  },
  {
    from: "/admin/features/people/groups/all-groups",
    to: "/admin/features/members/groups/all-groups",
  },
  {
    from: "/admin/features/people/groups/group-permissions",
    to: "/admin/features/members/groups/group-permissions",
  },
  {
    from: "/admin/features/people/groups/settings",
    to: "/admin/features/members/groups/settings",
  },
  {
    from: "/admin/features/login-and-security/security",
    to: "/admin/features/site/security",
  },
  {
    from: "/admin/features/login-and-security/security/settings",
    to: "/admin/features/site/security/settings",
  },
];
