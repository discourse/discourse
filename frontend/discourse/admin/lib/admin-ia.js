// Spike: generated from the admin IA handoff (data/structure.json, artifact 401 v10).
// `currentHref` is the closest admin page that exists today. Read it through
// admin-ia-registry.js, which adds plugin features.

export const ADMIN_IA_SECTIONS = [
  {
    id: "appearance",
    icon: "paintbrush",
    items: [
      {
        id: "themes-and-components",
        icon: "paintbrush",
        currentHref: "/admin/customize/themes",
        tabs: [
          {
            id: "themes",
            route: "adminConfig.customize.themes",
            details: ["adminCustomizeThemes"],
          },
          {
            id: "components",
            route: "adminConfig.customize.components",
          },
          {
            id: "theme-site-settings",
            route: "adminConfig.customize.themeSiteSettings",
          },
        ],
      },
      {
        id: "setup-wizard",
        icon: "wand-magic",
        currentHref: "/wizard",
        tabs: [
          {
            id: "setup-wizard",
            href: "/wizard",
          },
          {
            id: "design-wizard",
          },
        ],
      },
      {
        id: "branding",
        icon: "palette",
        currentHref: "/admin/config/logo",
        tabs: [
          {
            id: "logo",
            hasSettings: true,
            covers: ["adminConfig.logo"],
          },
          {
            id: "mobile",
            hasSettings: true,
          },
          {
            id: "email-and-social",
            hasSettings: true,
          },
          {
            id: "fonts",
            hasSettings: true,
            route: "adminConfig.fonts",
          },
          {
            id: "color-palettes",
            route: "adminConfig.colorPalettes",
            details: ["adminColorPalette"],
          },
        ],
      },
      {
        id: "interface-and-layout",
        icon: "table-cells",
        currentHref: "/admin/config/interface",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
            covers: ["adminConfig.interface"],
          },
          {
            id: "navigation",
            hasSettings: true,
            covers: ["adminConfig.navigation.settings"],
          },
          {
            id: "welcome-banner",
            route: "adminConfig.adminWelcomeBanner",
          },
        ],
      },
    ],
  },
  {
    id: "moderation",
    icon: "shield-halved",
    items: [
      {
        id: "review",
        icon: "flag",
        currentHref: "/review",
        tabs: [
          {
            id: "queue",
            route: "review",
            moderator: true,
          },
          {
            id: "settings",
            route: "review.settings",
          },
        ],
        moderator: true,
      },
      {
        id: "logs-and-screening",
        icon: "user-shield",
        currentHref: "/admin/logs/staff_action_logs",
        tabs: [
          {
            id: "staff-actions",
            route: "adminLogs.staffActionLogs",
            covers: ["adminLogs"],
            moderator: true,
          },
          {
            id: "screened-emails",
            route: "adminLogs.screenedEmails",
            moderator: true,
          },
          {
            id: "screened-ips",
            route: "adminLogs.screenedIpAddresses",
            moderator: true,
          },
          {
            id: "screened-urls",
            route: "adminLogs.screenedUrls",
            moderator: true,
          },
          {
            id: "search-logs",
            route: "adminSearchLogs",
            moderator: true,
          },
        ],
        moderator: true,
      },
      {
        id: "moderation",
        icon: "gavel",
        currentHref: "/admin/config/flags",
        tabs: [
          {
            id: "flags",
            route: "adminConfig.flags.index",
            covers: ["adminConfig.flags"],
            details: ["adminFlag", "adminFlagNew"],
          },
          {
            id: "settings",
            hasSettings: true,
            covers: ["adminConfig.flags.settings"],
          },
        ],
      },
      {
        id: "watched-words",
        icon: "eye",
        currentHref: "/admin/customize/watched_words",
        tabs: [
          {
            id: "block",
            route: "adminWatchedWords.action",
            routeModels: ["block"],
            covers: ["adminWatchedWords"],
            moderator: true,
          },
          {
            id: "censor",
            route: "adminWatchedWords.action",
            routeModels: ["censor"],
            moderator: true,
          },
          {
            id: "require-approval",
            route: "adminWatchedWords.action",
            routeModels: ["require_approval"],
            moderator: true,
          },
          {
            id: "flag",
            route: "adminWatchedWords.action",
            routeModels: ["flag"],
            moderator: true,
          },
          {
            id: "replace",
            route: "adminWatchedWords.action",
            routeModels: ["replace"],
            moderator: true,
          },
          {
            id: "link",
            route: "adminWatchedWords.action",
            routeModels: ["link"],
            moderator: true,
          },
          {
            id: "tag",
            route: "adminWatchedWords.action",
            routeModels: ["tag"],
            moderator: true,
          },
          {
            id: "silence",
            route: "adminWatchedWords.action",
            routeModels: ["silence"],
            moderator: true,
          },
        ],
        moderator: true,
      },
      {
        id: "trust-levels",
        icon: "user-shield",
        currentHref: "/admin/config/trust-levels",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
            covers: ["adminConfig.trustLevels.settings"],
          },
        ],
      },
      {
        id: "spam",
        icon: "robot",
        currentHref: "/admin/config/spam",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
            covers: ["adminConfig.spam.settings"],
          },
        ],
      },
    ],
  },
  {
    id: "login-and-authentication",
    icon: "right-to-bracket",
    items: [
      {
        id: "sign-up-and-login",
        icon: "unlock",
        currentHref: "/admin/config/login-and-authentication",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
            covers: ["adminConfig.login", "adminConfig.login.settings"],
          },
        ],
      },
      {
        id: "discourse-id",
        icon: "id-card",
        currentHref: "/admin/config/login-and-authentication/discourse-id",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
            route: "adminConfig.login.discourse-id",
          },
        ],
      },
      {
        id: "social-login",
        icon: "user-group",
        currentHref: "/admin/config/login-and-authentication/authenticators",
        tabs: [
          {
            id: "discord",
            hasSettings: true,
            covers: ["adminConfig.login.authenticators"],
          },
          {
            id: "facebook",
            hasSettings: true,
          },
          {
            id: "github",
            hasSettings: true,
          },
          {
            id: "google",
            hasSettings: true,
          },
          {
            id: "linkedin",
            hasSettings: true,
          },
          {
            id: "twitter",
            hasSettings: true,
          },
        ],
      },
      {
        id: "single-sign-on",
        icon: "key",
        currentHref: "/admin/config/login-and-authentication/discourseconnect",
        tabs: [
          {
            id: "discourseconnect",
            hasSettings: true,
            covers: ["adminConfig.login.discourseconnect"],
          },
        ],
      },
    ],
  },
  {
    id: "spaces",
    icon: "layer-group",
    items: [
      {
        id: "discussion",
        icon: "comment-dots",
        currentHref: "/admin/config/content",
        tabs: [
          {
            id: "posting",
            hasSettings: true,
            covers: [
              "adminConfig.content",
              "adminConfig.content.sharing",
              "adminConfig.content.postsAndTopics",
              "adminConfig.content.statsAndThresholds",
            ],
          },
          {
            id: "categories",
            hasSettings: true,
            route: "adminConfig.categoryManagement.type",
            routeModels: ["all"],
            covers: [
              "adminConfig.content.categoriesAndTags",
              "adminConfig.categoryManagement",
              "adminConfig.categoryManagement.settings",
            ],
          },
          {
            id: "tags",
            hasSettings: true,
            href: "/tag_groups",
            covers: ["adminConfig.content.categoriesAndTags"],
          },
        ],
      },
    ],
  },
  {
    id: "community",
    icon: "comments",
    items: [
      {
        id: "composer",
        icon: "pen-to-square",
        currentHref: "/admin/all-settings?filter=composer",
        tabs: [
          {
            id: "formatting",
            hasSettings: true,
            plugins: [
              "checklist",
              "discourse-details",
              "discourse-graphviz",
              "discourse-lazy-videos",
              "discourse-local-dates",
              "discourse-math",
              "footnote",
              "spoiler-alert",
            ],
          },
          {
            id: "form-templates",
            route: "adminCustomizeFormTemplates",
            details: [
              "adminFormTemplateEdit",
              "adminFormTemplateNew",
              "adminFormTemplateTranslations",
            ],
          },
        ],
      },
      {
        id: "emoji-and-reactions",
        icon: "face-grin-hearts",
        currentHref: "/admin/config/emoji",
        tabs: [
          {
            id: "emoji",
            hasSettings: true,
            route: "adminEmojis",
            covers: ["adminEmojis.settings"],
            details: ["adminEmojiNew", "adminEmojiImport"],
          },
          {
            id: "gifs",
            hasSettings: true,
            covers: ["adminConfig.gifs.settings"],
          },
        ],
      },
      {
        id: "uploads-and-previews",
        icon: "file-image",
        currentHref: "/admin/config/files",
        tabs: [
          {
            id: "files",
            hasSettings: true,
            covers: ["adminConfig.files.settings"],
          },
          {
            id: "onebox",
            hasSettings: true,
            covers: ["adminConfig.onebox.settings"],
          },
        ],
      },
    ],
  },
  {
    id: "members",
    icon: "users",
    items: [
      {
        id: "users",
        icon: "users",
        currentHref: "/admin/users/list/active",
        tabs: [
          {
            id: "all-users",
            route: "adminUsersList.show",
            routeModels: ["active"],
            covers: ["adminUsers", "adminUsersList.show"],
            details: ["adminUser", "adminBotsNew"],
            moderator: true,
          },
          {
            id: "settings",
            hasSettings: true,
            covers: ["adminUsers.settings"],
          },
        ],
        moderator: true,
      },
      {
        id: "groups",
        icon: "user-group",
        currentHref: "/admin/groups",
        tabs: [
          {
            id: "all-groups",
            route: "adminGroups",
            moderator: true,
          },
          {
            id: "group-permissions",
            hasSettings: true,
            covers: ["adminConfig.groupPermissions.settings"],
          },
          {
            id: "settings",
            hasSettings: true,
            covers: ["adminGroups.settings"],
          },
        ],
        moderator: true,
      },
      {
        id: "invites",
        icon: "paper-plane",
        currentHref: "/admin",
        tabs: [
          {
            id: "invites",
            stub: true,
          },
        ],
      },
      {
        id: "user-fields",
        icon: "user-pen",
        currentHref: "/admin/config/user-fields",
        tabs: [
          {
            id: "user-fields",
            route: "adminUserFields",
            details: ["adminUserFieldEdit", "adminUserFieldNew"],
          },
        ],
      },
      {
        id: "badges",
        icon: "certificate",
        currentHref: "/admin/badges",
        tabs: [
          {
            id: "badges",
            route: "adminBadges",
            details: ["adminBadge", "adminBadgeAward"],
          },
          {
            id: "settings",
            hasSettings: true,
            covers: ["adminBadges.settings"],
          },
        ],
      },
    ],
  },
  {
    id: "site",
    icon: "globe",
    items: [
      {
        id: "about-your-site",
        icon: "circle-info",
        currentHref: "/admin/config/about",
        tabs: [
          {
            id: "community",
            hasSettings: true,
            covers: ["adminConfig.about"],
          },
          {
            id: "organization",
            hasSettings: true,
          },
          {
            id: "legal",
            hasSettings: true,
            covers: ["adminConfig.legal.settings"],
          },
          {
            id: "site-admin",
            hasSettings: true,
            covers: ["adminConfig.siteAdmin"],
          },
          {
            id: "advanced",
            advanced: true,
            hasSettings: true,
          },
        ],
      },
      {
        id: "domain",
        icon: "link",
        currentHref: "/admin",
        tabs: [
          {
            id: "domain",
            stub: true,
          },
        ],
      },
      {
        id: "tracking-and-seo",
        icon: "chart-pie",
        currentHref: "/admin/config/analytics-and-seo",
        tabs: [
          {
            id: "analytics",
            hasSettings: true,
            covers: ["adminAnalytics"],
          },
          {
            id: "search-engines",
            hasSettings: true,
          },
          {
            id: "crawlers",
            hasSettings: true,
          },
          {
            id: "permalinks",
            hasSettings: true,
            route: "adminPermalinks",
            covers: ["adminPermalinks.settings"],
            details: ["adminPermalink", "adminPermalinkNew"],
          },
          {
            id: "robots-txt",
            route: "adminCustomizeRobotsTxt",
          },
        ],
      },
      {
        id: "user-defaults",
        icon: "circle-user",
        currentHref: "/admin/config/user-defaults",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
            covers: ["adminConfig.userDefaults.settings"],
          },
        ],
      },
      {
        id: "notifications",
        icon: "bell",
        currentHref: "/admin/config/notifications",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
            covers: ["adminConfig.notifications.settings"],
          },
        ],
      },
      {
        id: "localization",
        icon: "globe",
        currentHref: "/admin/config/localization",
        tabs: [
          {
            id: "languages",
            hasSettings: true,
            covers: ["adminConfig.localization.settings"],
          },
          {
            id: "site-texts",
            route: "adminSiteText",
            details: ["adminSiteTextEdit"],
          },
        ],
      },
      {
        id: "search",
        icon: "magnifying-glass",
        currentHref: "/admin/all-settings?filter=search",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
            covers: ["adminConfig.search.settings"],
          },
        ],
      },
      {
        id: "security",
        icon: "lock",
        currentHref: "/admin/config/security",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
            covers: ["adminConfig.security.settings"],
          },
        ],
      },
      {
        id: "email-settings",
        icon: "gear",
        currentHref: "/admin/email",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
            covers: ["adminEmail"],
          },
          {
            id: "server",
            route: "adminEmail.serverSettings",
          },
          {
            id: "incoming",
            hasSettings: true,
          },
          {
            id: "appearance",
            route: "adminCustomizeEmailStyle",
            covers: ["adminCustomizeEmailStyle.edit"],
          },
          {
            id: "templates",
            route: "adminEmailTemplates",
            details: ["adminEmailTemplateEdit"],
          },
          {
            id: "preview",
            route: "adminEmail.previewDigest",
          },
          {
            id: "advanced-test",
            route: "adminEmail.advancedTest",
          },
        ],
      },
      {
        id: "updates",
        icon: "arrows-rotate",
        currentHref: "/admin/whats-new",
        tabs: [
          {
            id: "what-s-new",
            route: "admin.whatsNew",
            moderator: true,
          },
          {
            id: "upcoming-changes",
            route: "adminConfig.upcomingChanges",
          },
          {
            id: "experimental",
            hasSettings: true,
            covers: ["adminConfig.experimental.settings"],
          },
        ],
        moderator: true,
      },
      {
        id: "manage-account",
        icon: "id-card",
        currentHref: "/admin/section/account",
        tabs: [],
      },
      {
        id: "support",
        icon: "life-ring",
        currentHref: "/admin/section/account",
        tabs: [],
      },
    ],
  },
  {
    id: "monetization",
    icon: "coins",
    items: [],
  },
  {
    id: "analytics",
    icon: "chart-line",
    items: [
      {
        id: "dashboard",
        icon: "gauge-high",
        currentHref: "/admin/dashboard",
        tabs: [
          {
            id: "highlights",
            route: "adminDashboard",
            moderator: true,
          },
        ],
        moderator: true,
      },
      {
        id: "reports",
        icon: "chart-bar",
        currentHref: "/admin/reports",
        tabs: [
          {
            id: "reports",
            route: "adminReports",
            details: ["adminReport"],
            moderator: true,
          },
          {
            id: "settings",
            hasSettings: true,
          },
        ],
        moderator: true,
      },
    ],
  },
  {
    id: "ai",
    icon: "wand-magic-sparkles",
    items: [],
  },
  {
    id: "integrations",
    icon: "plug",
    items: [],
  },
  {
    id: "developers",
    icon: "code",
    items: [
      {
        id: "api-keys",
        icon: "key",
        currentHref: "/admin/api/keys",
        tabs: [
          {
            id: "api-keys",
            route: "adminApiKeys",
            details: ["adminApiKey", "adminApiKeyNew"],
          },
          {
            id: "user-api-keys",
            hasSettings: true,
          },
          {
            id: "settings",
            hasSettings: true,
            covers: ["adminApiKeys.settings"],
          },
        ],
      },
      {
        id: "webhooks",
        icon: "arrows-rotate",
        currentHref: "/admin/api/web_hooks",
        tabs: [
          {
            id: "settings",
            route: "adminWebHooks",
            details: ["adminWebHook", "adminWebHookEdit", "adminWebHookNew"],
          },
        ],
      },
      {
        id: "mcp-server",
        icon: "plug",
        currentHref: "/admin/all-settings?filter=mcp",
        tabs: [
          {
            id: "overview",
            route: "adminConfig.mcp.index",
            overview: true,
          },
          {
            id: "capabilities",
            route: "adminConfig.mcp.capabilities",
          },
          {
            id: "access",
            route: "adminConfig.mcp.access",
            details: ["adminMcpAccessNew", "adminMcpAccessEdit"],
          },
          {
            id: "oauth-clients",
            route: "adminConfig.mcp.clients",
            details: [
              "adminMcpClientNew",
              "adminMcpClient",
              "adminMcpClientEdit",
            ],
          },
          {
            id: "authorizations",
            route: "adminConfig.mcp.authorizations",
          },
          {
            id: "activity",
            route: "adminConfig.mcp.activity",
          },
          {
            id: "settings",
            hasSettings: true,
            covers: ["adminConfig.mcp.settings"],
          },
        ],
      },
      {
        id: "embed-on-your-site",
        icon: "code",
        currentHref: "/admin/customize/embedding",
        tabs: [
          {
            id: "hosts",
            route: "adminEmbedding.index",
            covers: ["adminEmbedding"],
            details: ["adminEmbeddingHostNew", "adminEmbeddingHost"],
          },
          {
            id: "posts-and-topics",
            hasSettings: true,
            route: "adminEmbedding.postsAndTopics",
          },
          {
            id: "crawlers",
            hasSettings: true,
            route: "adminEmbedding.crawlers",
          },
          {
            id: "settings",
            hasSettings: true,
            covers: ["adminEmbedding.settings"],
          },
        ],
      },
      {
        id: "developer",
        icon: "keyboard",
        currentHref: "/admin/config/developer",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
            covers: ["adminConfig.developer.settings"],
          },
          {
            id: "error-logs",
            href: "/logs",
          },
          {
            id: "background-jobs",
            href: "/sidekiq",
          },
          {
            id: "safe-mode",
            href: "/safe-mode",
          },
        ],
      },
      {
        id: "rate-limits",
        icon: "rocket",
        currentHref: "/admin/all-settings?filter=rate_limit",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
            covers: ["adminConfig.rate-limits.settings"],
          },
        ],
      },
    ],
  },
  {
    id: "advanced",
    icon: "screwdriver-wrench",
    items: [
      {
        id: "all-settings",
        icon: "gears",
        currentHref: "/admin/all-settings",
        tabs: [
          {
            id: "settings",
            route: "adminAllSettings",
            covers: ["adminSiteSettingsCategory", "adminSiteSettings"],
          },
        ],
      },
      {
        id: "plugins",
        icon: "puzzle-piece",
        currentHref: "/admin/plugins",
        tabs: [
          {
            id: "settings",
            route: "adminPlugins.index",
          },
        ],
      },
      {
        id: "backups",
        icon: "box-archive",
        currentHref: "/admin/backups",
        tabs: [
          {
            id: "overview",
            overview: true,
          },
          {
            id: "backups",
            route: "admin.backups",
          },
          {
            id: "logs",
            route: "admin.backups.logs",
          },
          {
            id: "settings",
            hasSettings: true,
            covers: ["admin.backups.settings"],
          },
        ],
      },
      {
        id: "email-logs",
        icon: "square-envelope",
        currentHref: "/admin/email-logs/sent",
        tabs: [
          {
            id: "sent",
            route: "adminEmailLogs.sent",
            covers: ["adminEmailLogs"],
          },
          {
            id: "skipped",
            route: "adminEmailLogs.skipped",
          },
          {
            id: "bounced",
            route: "adminEmailLogs.bounced",
          },
          {
            id: "received",
            route: "adminEmailLogs.received",
          },
          {
            id: "rejected",
            route: "adminEmailLogs.rejected",
          },
        ],
      },
      {
        id: "problem-checks",
        icon: "heart-pulse",
        currentHref: "/admin/problem-checks",
        tabs: [
          {
            id: "overview",
            overview: true,
          },
          {
            id: "problems",
            href: "/admin/problem-checks",
            moderator: true,
          },
          {
            id: "checks",
            route: "adminProblemChecks",
          },
        ],
        moderator: true,
      },
    ],
  },
];
