// The admin IA sections, for the admin sidebar: a copy of what it needs of
// admin/lib/admin-ia.js, which holds the full registry and isn't in the app
// bundle. Change both; the admin IA coherence test checks they match
// (`plugins` is only here).

export const ADMIN_IA_NAV_SECTIONS = [
  {
    id: "appearance",
    icon: "paintbrush",
    routes: [
      "adminColorPalette",
      "adminConfig.adminWelcomeBanner",
      "adminConfig.colorPalettes",
      "adminConfig.customize.components",
      "adminConfig.customize.themeSiteSettings",
      "adminConfig.customize.themes",
      "adminConfig.fonts",
      "adminConfig.interface",
      "adminConfig.logo",
      "adminConfig.navigation.settings",
      "adminCustomizeThemes",
    ],
    plugins: [],
    items: [
      {
        id: "themes-and-components",
        icon: "paintbrush",
        routes: [
          "adminConfig.customize.components",
          "adminConfig.customize.themeSiteSettings",
          "adminConfig.customize.themes",
          "adminCustomizeThemes",
        ],
      },
      {
        id: "setup-wizard",
        icon: "wand-magic",
      },
      {
        id: "branding",
        icon: "palette",
        routes: [
          "adminColorPalette",
          "adminConfig.colorPalettes",
          "adminConfig.fonts",
          "adminConfig.logo",
        ],
      },
      {
        id: "interface-and-layout",
        icon: "table-cells",
        routes: [
          "adminConfig.adminWelcomeBanner",
          "adminConfig.interface",
          "adminConfig.navigation.settings",
        ],
      },
    ],
  },
  {
    id: "moderation",
    icon: "shield-halved",
    routes: [
      "adminConfig.flags",
      "adminConfig.flags.index",
      "adminConfig.flags.settings",
      "adminConfig.spam.settings",
      "adminConfig.trustLevels.settings",
      "adminFlag",
      "adminFlagNew",
      "adminLogs",
      "adminLogs.screenedEmails",
      "adminLogs.screenedIpAddresses",
      "adminLogs.screenedUrls",
      "adminLogs.staffActionLogs",
      "adminSearchLogs",
      "adminWatchedWords",
      "adminWatchedWords.action",
      "review",
      "review.settings",
    ],
    plugins: [],
    items: [
      {
        id: "review",
        icon: "flag",
        routes: ["review", "review.settings"],
        moderator: true,
      },
      {
        id: "logs-and-screening",
        icon: "user-shield",
        routes: [
          "adminLogs",
          "adminLogs.screenedEmails",
          "adminLogs.screenedIpAddresses",
          "adminLogs.screenedUrls",
          "adminLogs.staffActionLogs",
          "adminSearchLogs",
        ],
        moderator: true,
      },
      {
        id: "moderation",
        icon: "gavel",
        routes: [
          "adminConfig.flags",
          "adminConfig.flags.index",
          "adminConfig.flags.settings",
          "adminFlag",
          "adminFlagNew",
        ],
      },
      {
        id: "watched-words",
        icon: "eye",
        routes: ["adminWatchedWords", "adminWatchedWords.action"],
        moderator: true,
      },
      {
        id: "trust-levels",
        icon: "user-shield",
        routes: ["adminConfig.trustLevels.settings"],
      },
      {
        id: "spam",
        icon: "robot",
        routes: ["adminConfig.spam.settings"],
      },
    ],
    moderator: true,
  },
  {
    id: "login-and-authentication",
    icon: "right-to-bracket",
    routes: [
      "adminConfig.login",
      "adminConfig.login.authenticators",
      "adminConfig.login.discourse-id",
      "adminConfig.login.discourseconnect",
      "adminConfig.login.settings",
    ],
    plugins: [
      "discourse-apple-auth",
      "discourse-login-with-amazon",
      "discourse-lti",
      "discourse-microsoft-auth",
      "discourse-oauth2-basic",
      "discourse-openid-connect",
    ],
    items: [
      {
        id: "sign-up-and-login",
        icon: "unlock",
        routes: ["adminConfig.login", "adminConfig.login.settings"],
      },
      {
        id: "discourse-id",
        icon: "id-card",
        routes: ["adminConfig.login.discourse-id"],
      },
      {
        id: "social-login",
        icon: "user-group",
        routes: ["adminConfig.login.authenticators"],
      },
      {
        id: "single-sign-on",
        icon: "key",
        routes: ["adminConfig.login.discourseconnect"],
      },
    ],
  },
  {
    id: "spaces",
    icon: "layer-group",
    routes: [
      "adminConfig.categoryManagement",
      "adminConfig.categoryManagement.settings",
      "adminConfig.categoryManagement.type",
      "adminConfig.content",
      "adminConfig.content.categoriesAndTags",
      "adminConfig.content.postsAndTopics",
      "adminConfig.content.sharing",
      "adminConfig.content.statsAndThresholds",
    ],
    plugins: [],
    items: [
      {
        id: "discussion",
        icon: "comment-dots",
        routes: [
          "adminConfig.categoryManagement",
          "adminConfig.categoryManagement.settings",
          "adminConfig.categoryManagement.type",
          "adminConfig.content",
          "adminConfig.content.categoriesAndTags",
          "adminConfig.content.postsAndTopics",
          "adminConfig.content.sharing",
          "adminConfig.content.statsAndThresholds",
        ],
      },
    ],
  },
  {
    id: "community",
    icon: "comments",
    routes: [
      "adminConfig.files.settings",
      "adminConfig.gifs.settings",
      "adminConfig.onebox.settings",
      "adminCustomizeFormTemplates",
      "adminEmojiImport",
      "adminEmojiNew",
      "adminEmojis",
      "adminEmojis.settings",
      "adminFormTemplateEdit",
      "adminFormTemplateNew",
      "adminFormTemplateTranslations",
    ],
    plugins: [
      "checklist",
      "discourse-details",
      "discourse-graphviz",
      "discourse-lazy-videos",
      "discourse-local-dates",
      "discourse-math",
      "discourse-reactions",
      "discourse-templates",
      "footnote",
      "poll",
      "spoiler-alert",
    ],
    items: [
      {
        id: "composer",
        icon: "pen-to-square",
        routes: [
          "adminCustomizeFormTemplates",
          "adminFormTemplateEdit",
          "adminFormTemplateNew",
          "adminFormTemplateTranslations",
        ],
      },
      {
        id: "emoji-and-reactions",
        icon: "face-grin-hearts",
        routes: [
          "adminConfig.gifs.settings",
          "adminEmojiImport",
          "adminEmojiNew",
          "adminEmojis",
          "adminEmojis.settings",
        ],
      },
      {
        id: "uploads-and-previews",
        icon: "file-image",
        routes: ["adminConfig.files.settings", "adminConfig.onebox.settings"],
      },
    ],
  },
  {
    id: "members",
    icon: "users",
    routes: [
      "adminBadge",
      "adminBadgeAward",
      "adminBadges",
      "adminBadges.settings",
      "adminBotsNew",
      "adminConfig.groupPermissions.settings",
      "adminGroups",
      "adminGroups.settings",
      "adminUser",
      "adminUserFieldEdit",
      "adminUserFieldNew",
      "adminUserFields",
      "adminUsers",
      "adminUsers.settings",
      "adminUsersList.show",
    ],
    plugins: ["discourse-user-notes"],
    items: [
      {
        id: "users",
        icon: "users",
        routes: [
          "adminBotsNew",
          "adminUser",
          "adminUsers",
          "adminUsers.settings",
          "adminUsersList.show",
        ],
        moderator: true,
      },
      {
        id: "groups",
        icon: "user-group",
        routes: [
          "adminConfig.groupPermissions.settings",
          "adminGroups",
          "adminGroups.settings",
        ],
        moderator: true,
      },
      {
        id: "invites",
        icon: "paper-plane",
      },
      {
        id: "user-fields",
        icon: "user-pen",
        routes: ["adminUserFieldEdit", "adminUserFieldNew", "adminUserFields"],
      },
      {
        id: "badges",
        icon: "certificate",
        routes: [
          "adminBadge",
          "adminBadgeAward",
          "adminBadges",
          "adminBadges.settings",
        ],
      },
    ],
    moderator: true,
  },
  {
    id: "site",
    icon: "globe",
    routes: [
      "admin.whatsNew",
      "adminAnalytics",
      "adminConfig.about",
      "adminConfig.experimental.settings",
      "adminConfig.legal.settings",
      "adminConfig.localization.settings",
      "adminConfig.notifications.settings",
      "adminConfig.search.settings",
      "adminConfig.security.settings",
      "adminConfig.siteAdmin",
      "adminConfig.upcomingChanges",
      "adminConfig.userDefaults.settings",
      "adminCustomizeEmailStyle",
      "adminCustomizeEmailStyle.edit",
      "adminCustomizeRobotsTxt",
      "adminEmail",
      "adminEmail.advancedTest",
      "adminEmail.previewDigest",
      "adminEmail.serverSettings",
      "adminEmailTemplateEdit",
      "adminEmailTemplates",
      "adminPermalink",
      "adminPermalinkNew",
      "adminPermalinks",
      "adminPermalinks.settings",
      "adminSiteText",
      "adminSiteTextEdit",
    ],
    plugins: ["discourse-captcha"],
    items: [
      {
        id: "about-your-site",
        icon: "circle-info",
        routes: [
          "adminConfig.about",
          "adminConfig.legal.settings",
          "adminConfig.siteAdmin",
        ],
      },
      {
        id: "domain",
        icon: "link",
      },
      {
        id: "tracking-and-seo",
        icon: "chart-pie",
        routes: [
          "adminAnalytics",
          "adminCustomizeRobotsTxt",
          "adminPermalink",
          "adminPermalinkNew",
          "adminPermalinks",
          "adminPermalinks.settings",
        ],
      },
      {
        id: "user-defaults",
        icon: "circle-user",
        routes: ["adminConfig.userDefaults.settings"],
      },
      {
        id: "notifications",
        icon: "bell",
        routes: ["adminConfig.notifications.settings"],
      },
      {
        id: "localization",
        icon: "globe",
        routes: [
          "adminConfig.localization.settings",
          "adminSiteText",
          "adminSiteTextEdit",
        ],
      },
      {
        id: "search",
        icon: "magnifying-glass",
        routes: ["adminConfig.search.settings"],
      },
      {
        id: "security",
        icon: "lock",
        routes: ["adminConfig.security.settings"],
      },
      {
        id: "email-settings",
        icon: "gear",
        routes: [
          "adminCustomizeEmailStyle",
          "adminCustomizeEmailStyle.edit",
          "adminEmail",
          "adminEmail.advancedTest",
          "adminEmail.previewDigest",
          "adminEmail.serverSettings",
          "adminEmailTemplateEdit",
          "adminEmailTemplates",
        ],
      },
      {
        id: "updates",
        icon: "arrows-rotate",
        routes: [
          "admin.whatsNew",
          "adminConfig.experimental.settings",
          "adminConfig.upcomingChanges",
        ],
        moderator: true,
      },
      {
        id: "manage-account",
        icon: "id-card",
        empty: true,
      },
      {
        id: "support",
        icon: "life-ring",
        empty: true,
      },
    ],
    moderator: true,
  },
  {
    id: "monetization",
    icon: "coins",
    routes: [],
    plugins: [],
    items: [],
  },
  {
    id: "analytics",
    icon: "chart-line",
    routes: ["adminDashboard", "adminReport", "adminReports"],
    plugins: [],
    items: [
      {
        id: "dashboard",
        icon: "gauge-high",
        routes: ["adminDashboard"],
        moderator: true,
      },
      {
        id: "reports",
        icon: "chart-bar",
        routes: ["adminReport", "adminReports"],
        moderator: true,
      },
    ],
    moderator: true,
  },
  {
    id: "ai",
    icon: "wand-magic-sparkles",
    routes: [],
    plugins: [],
    items: [],
  },
  {
    id: "integrations",
    icon: "plug",
    routes: [],
    plugins: [],
    items: [],
  },
  {
    id: "developers",
    icon: "code",
    routes: [
      "adminApiKey",
      "adminApiKeyNew",
      "adminApiKeys",
      "adminApiKeys.settings",
      "adminConfig.developer.settings",
      "adminConfig.mcp.access",
      "adminConfig.mcp.activity",
      "adminConfig.mcp.authorizations",
      "adminConfig.mcp.capabilities",
      "adminConfig.mcp.clients",
      "adminConfig.mcp.index",
      "adminConfig.mcp.settings",
      "adminConfig.rate-limits.settings",
      "adminEmbedding",
      "adminEmbedding.crawlers",
      "adminEmbedding.index",
      "adminEmbedding.postsAndTopics",
      "adminEmbedding.settings",
      "adminEmbeddingHost",
      "adminEmbeddingHostNew",
      "adminMcpAccessEdit",
      "adminMcpAccessNew",
      "adminMcpClient",
      "adminMcpClientEdit",
      "adminMcpClientNew",
      "adminWebHook",
      "adminWebHookEdit",
      "adminWebHookNew",
      "adminWebHooks",
    ],
    plugins: [],
    items: [
      {
        id: "api-keys",
        icon: "key",
        routes: [
          "adminApiKey",
          "adminApiKeyNew",
          "adminApiKeys",
          "adminApiKeys.settings",
        ],
      },
      {
        id: "webhooks",
        icon: "arrows-rotate",
        routes: [
          "adminWebHook",
          "adminWebHookEdit",
          "adminWebHookNew",
          "adminWebHooks",
        ],
      },
      {
        id: "mcp-server",
        icon: "plug",
        routes: [
          "adminConfig.mcp.access",
          "adminConfig.mcp.activity",
          "adminConfig.mcp.authorizations",
          "adminConfig.mcp.capabilities",
          "adminConfig.mcp.clients",
          "adminConfig.mcp.index",
          "adminConfig.mcp.settings",
          "adminMcpAccessEdit",
          "adminMcpAccessNew",
          "adminMcpClient",
          "adminMcpClientEdit",
          "adminMcpClientNew",
        ],
      },
      {
        id: "embed-on-your-site",
        icon: "code",
        routes: [
          "adminEmbedding",
          "adminEmbedding.crawlers",
          "adminEmbedding.index",
          "adminEmbedding.postsAndTopics",
          "adminEmbedding.settings",
          "adminEmbeddingHost",
          "adminEmbeddingHostNew",
        ],
      },
      {
        id: "debug",
        icon: "keyboard",
        routes: ["adminConfig.developer.settings"],
      },
      {
        id: "rate-limits",
        icon: "rocket",
        routes: ["adminConfig.rate-limits.settings"],
      },
    ],
  },
  {
    id: "advanced",
    icon: "screwdriver-wrench",
    routes: [
      "admin.backups",
      "admin.backups.logs",
      "admin.backups.settings",
      "adminAllSettings",
      "adminEmailLogs",
      "adminEmailLogs.bounced",
      "adminEmailLogs.received",
      "adminEmailLogs.rejected",
      "adminEmailLogs.sent",
      "adminEmailLogs.skipped",
      "adminPlugins.index",
      "adminProblemChecks",
      "adminSiteSettings",
      "adminSiteSettingsCategory",
    ],
    plugins: [],
    items: [
      {
        id: "all-settings",
        icon: "gears",
        routes: [
          "adminAllSettings",
          "adminSiteSettings",
          "adminSiteSettingsCategory",
        ],
      },
      {
        id: "plugins",
        icon: "puzzle-piece",
        routes: ["adminPlugins.index"],
      },
      {
        id: "backups",
        icon: "box-archive",
        routes: [
          "admin.backups",
          "admin.backups.logs",
          "admin.backups.settings",
        ],
      },
      {
        id: "email-logs",
        icon: "square-envelope",
        routes: [
          "adminEmailLogs",
          "adminEmailLogs.bounced",
          "adminEmailLogs.received",
          "adminEmailLogs.rejected",
          "adminEmailLogs.sent",
          "adminEmailLogs.skipped",
        ],
      },
      {
        id: "problem-checks",
        icon: "heart-pulse",
        routes: ["adminProblemChecks"],
        moderator: true,
      },
    ],
    moderator: true,
  },
];

// The groups the sidebar's Features section links to. A group's id is
// its own section's; its page of cards shows that section's features and each
// `card` section as one card (`after` a feature), minus the hidden features.
export const ADMIN_IA_NAV_GROUPS = [
  {
    id: "appearance",
    entries: [
      {
        section: "appearance",
      },
    ],
  },
  {
    id: "community",
    entries: [
      {
        section: "moderation",
        card: true,
      },
      {
        section: "login-and-authentication",
        card: true,
      },
      {
        section: "spaces",
        card: true,
      },
      {
        section: "community",
      },
    ],
  },
  {
    id: "members",
    entries: [
      {
        section: "members",
      },
    ],
  },
  {
    id: "site",
    entries: [
      {
        section: "site",
      },
      {
        section: "monetization",
        card: true,
        after: "security",
      },
    ],
  },
  {
    id: "analytics",
    entries: [
      {
        section: "analytics",
      },
    ],
  },
  {
    id: "ai",
    entries: [
      {
        section: "ai",
        card: true,
      },
    ],
  },
  {
    id: "integrations",
    entries: [
      {
        section: "integrations",
      },
    ],
  },
  {
    id: "developers",
    entries: [
      {
        section: "developers",
      },
    ],
  },
  {
    id: "advanced",
    entries: [
      {
        section: "advanced",
      },
    ],
  },
];

export const ADMIN_IA_HIDDEN_ITEMS = [
  "dashboard",
  "updates",
  "manage-account",
  "support",
];
