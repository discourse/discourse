// Spike: the admin IA sections, for the admin sidebar. Generated with
// admin/lib/admin-ia.js, which holds the full registry.

export const ADMIN_IA_NAV_SECTIONS = [
  {
    id: "your-site",
    icon: "globe",
    routes: [
      "admin.whatsNew",
      "adminConfig.about",
      "adminConfig.experimental.settings",
      "adminConfig.legal.settings",
      "adminConfig.siteAdmin",
      "adminConfig.upcomingChanges",
      "adminCustomizeEmailStyle",
      "adminCustomizeEmailStyle.edit",
      "adminEmail",
      "adminEmail.advancedTest",
      "adminEmail.previewDigest",
      "adminEmail.serverSettings",
      "adminEmailTemplates",
    ],
    plugins: [],
    items: [
      {
        id: "about-your-site",
        icon: "circle-info",
      },
      {
        id: "setup-wizard",
        icon: "wand-magic",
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
      {
        id: "updates",
        icon: "arrows-rotate",
        moderator: true,
      },
      {
        id: "email-settings",
        icon: "gear",
      },
    ],
    moderator: true,
  },
  {
    id: "appearance",
    icon: "paintbrush",
    routes: [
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
      },
      {
        id: "branding",
        icon: "palette",
      },
      {
        id: "interface-and-layout",
        icon: "table-cells",
      },
      {
        id: "navigation",
        icon: "diagram-project",
      },
      {
        id: "welcome-banner",
        icon: "sign-hanging",
      },
    ],
  },
  {
    id: "talk-together",
    icon: "comments",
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
      },
    ],
  },
  {
    id: "organize-and-publish",
    icon: "book-open",
    routes: [
      "adminAnalytics",
      "adminCustomizeRobotsTxt",
      "adminPermalinks",
      "adminPermalinks.settings",
    ],
    plugins: [],
    items: [
      {
        id: "tracking-and-seo",
        icon: "chart-pie",
      },
      {
        id: "permalinks",
        icon: "link",
        after: "policies",
      },
    ],
  },
  {
    id: "collaborate",
    icon: "handshake",
    routes: [],
    plugins: [],
    items: [],
  },
  {
    id: "member-experience",
    icon: "face-smile",
    routes: [
      "adminConfig.localization.settings",
      "adminConfig.notifications.settings",
      "adminConfig.search.settings",
      "adminConfig.userDefaults.settings",
      "adminSiteText",
    ],
    plugins: [],
    items: [
      {
        id: "notifications",
        icon: "bell",
      },
      {
        id: "user-defaults",
        icon: "circle-user",
      },
      {
        id: "localization",
        icon: "globe",
      },
      {
        id: "search",
        icon: "magnifying-glass",
      },
    ],
  },
  {
    id: "writing",
    icon: "pen-nib",
    routes: [
      "adminConfig.files.settings",
      "adminConfig.gifs.settings",
      "adminConfig.onebox.settings",
      "adminCustomizeFormTemplates",
      "adminEmojis",
      "adminEmojis.settings",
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
      },
      {
        id: "emoji-and-reactions",
        icon: "face-grin-hearts",
      },
      {
        id: "uploads-and-previews",
        icon: "file-image",
      },
    ],
  },
  {
    id: "recognition",
    icon: "award",
    routes: ["adminBadges", "adminBadges.settings"],
    plugins: [],
    items: [
      {
        id: "badges",
        icon: "certificate",
      },
    ],
  },
  {
    id: "people",
    icon: "users",
    routes: [
      "adminConfig.groupPermissions.settings",
      "adminGroups",
      "adminGroups.settings",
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
        moderator: true,
      },
      {
        id: "groups",
        icon: "user-group",
        moderator: true,
      },
    ],
    moderator: true,
  },
  {
    id: "login-and-security",
    icon: "right-to-bracket",
    routes: [
      "adminConfig.login",
      "adminConfig.login.authenticators",
      "adminConfig.login.discourse-id",
      "adminConfig.login.discourseconnect",
      "adminConfig.login.settings",
      "adminConfig.security.settings",
    ],
    plugins: [
      "discourse-apple-auth",
      "discourse-captcha",
      "discourse-login-with-amazon",
      "discourse-lti",
      "discourse-microsoft-auth",
      "discourse-oauth2-basic",
      "discourse-openid-connect",
    ],
    items: [
      {
        id: "login-and-authentication",
        icon: "unlock",
      },
      {
        id: "login-providers",
        icon: "key",
        empty: true,
      },
      {
        id: "security",
        icon: "lock",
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
        moderator: true,
      },
      {
        id: "moderation",
        icon: "gavel",
      },
      {
        id: "watched-words",
        icon: "eye",
        moderator: true,
      },
      {
        id: "logs-and-screening",
        icon: "user-shield",
        moderator: true,
      },
      {
        id: "trust-levels",
        icon: "user-shield",
      },
      {
        id: "spam",
        icon: "robot",
      },
    ],
    moderator: true,
  },
  {
    id: "analytics",
    icon: "chart-line",
    routes: [
      "admin.dashboard",
      "adminDashboard",
      "adminReports",
      "adminReports.dashboardSettings",
    ],
    plugins: [],
    items: [
      {
        id: "dashboard",
        icon: "gauge-high",
        moderator: true,
      },
      {
        id: "reports",
        icon: "chart-bar",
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
      "adminWebHooks",
    ],
    plugins: ["styleguide"],
    items: [
      {
        id: "api-keys",
        icon: "key",
      },
      {
        id: "webhooks",
        icon: "arrows-rotate",
      },
      {
        id: "mcp-server",
        icon: "plug",
      },
      {
        id: "embed-on-your-site",
        icon: "code",
      },
      {
        id: "developer",
        icon: "keyboard",
      },
      {
        id: "rate-limits",
        icon: "rocket",
      },
    ],
  },
  {
    id: "monetization",
    icon: "coins",
    routes: [],
    plugins: [],
    items: [],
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
      },
      {
        id: "plugins",
        icon: "puzzle-piece",
      },
      {
        id: "backups",
        icon: "box-archive",
      },
      {
        id: "email-logs",
        icon: "square-envelope",
      },
      {
        id: "problem-checks",
        icon: "heart-pulse",
      },
    ],
  },
];
