// Spike: generated from the admin IA handoff (data/structure.json, artifact 401 v10).
// `currentHref` is the closest admin page that exists today. Read it through
// admin-ia-registry.js, which adds plugin features.

export const ADMIN_IA_SECTIONS = [
  {
    id: "your-site",
    icon: "globe",
    items: [
      {
        id: "about-your-site",
        icon: "circle-info",
        currentHref: "/admin/config/about",
        tabs: [
          {
            id: "general",
            hasSettings: true,
            route: "adminConfig.about",
          },
          {
            id: "legal",
            hasSettings: true,
            covers: ["adminConfig.legal.settings"],
          },
          {
            id: "site-admin",
            hasSettings: true,
            route: "adminConfig.siteAdmin",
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
            href: "/wizard",
          },
        ],
      },
      {
        id: "manage-account",
        icon: "id-card",
        currentHref: "/admin/section/account",
        tabs: [
          {
            id: "settings",
            route: "adminSection.account",
          },
        ],
      },
      {
        id: "support",
        icon: "life-ring",
        currentHref: "/admin/section/account",
        tabs: [
          {
            id: "settings",
            route: "adminSection.account",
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
          {
            id: "manage-updates",
            route: "adminSection.account",
          },
        ],
        moderator: true,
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
            href: "/admin/email",
          },
          {
            id: "appearance",
            route: "adminCustomizeEmailStyle",
            covers: ["adminCustomizeEmailStyle.edit"],
          },
          {
            id: "templates",
            route: "adminEmailTemplates",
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
    ],
  },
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
            id: "fonts",
            hasSettings: true,
            route: "adminConfig.fonts",
          },
          {
            id: "color-palettes",
            route: "adminConfig.colorPalettes",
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
        ],
      },
      {
        id: "navigation",
        icon: "diagram-project",
        currentHref: "/admin/config/navigation",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
            covers: ["adminConfig.navigation.settings"],
          },
        ],
      },
      {
        id: "welcome-banner",
        icon: "sign-hanging",
        currentHref: "/admin/config/welcome-banner",
        tabs: [
          {
            id: "settings",
            route: "adminConfig.adminWelcomeBanner",
          },
        ],
      },
    ],
  },
  {
    id: "talk-together",
    icon: "comments",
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
      {
        id: "chat",
        icon: "comment",
        currentHref: "/admin/plugins/chat",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
          },
          {
            id: "incoming-webhooks",
            href: "/admin/plugins/chat",
          },
        ],
      },
      {
        id: "live",
        icon: "video",
        currentHref: "/admin/site_settings/category/all_results?filter=live",
        tabs: [
          {
            id: "live-rooms",
            hasSettings: true,
          },
          {
            id: "recordings",
            href: "/admin/site_settings/category/all_results?filter=live",
          },
          {
            id: "reports",
            href: "/admin/site_settings/category/all_results?filter=live",
          },
          {
            id: "settings",
            href: "/admin/site_settings/category/all_results?filter=live",
          },
        ],
        isNew: true,
      },
      {
        id: "events",
        icon: "calendar-days",
        currentHref: "/admin/plugins/discourse-calendar",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
          },
          {
            id: "holidays",
            href: "/admin/plugins/discourse-calendar",
          },
        ],
      },
    ],
  },
  {
    id: "organize-and-publish",
    icon: "book-open",
    items: [
      {
        id: "documentation",
        icon: "book",
        currentHref: "/admin/plugins/discourse-doc-categories",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
          },
        ],
      },
      {
        id: "solved",
        icon: "square-check",
        currentHref: "/admin/plugins/discourse-solved",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
          },
        ],
      },
      {
        id: "topic-voting",
        icon: "check-to-slot",
        currentHref: "/admin/plugins/discourse-topic-voting",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
          },
        ],
      },
      {
        id: "blog",
        icon: "newspaper",
        currentHref: "/admin/site_settings/category/all_results?filter=blog",
        tabs: [
          {
            id: "blogs",
            hasSettings: true,
          },
          {
            id: "themes",
            href: "/admin/site_settings/category/all_results?filter=blog",
          },
          {
            id: "settings",
            href: "/admin/site_settings/category/all_results?filter=blog",
          },
        ],
      },
      {
        id: "post-voting",
        icon: "arrow-up-wide-short",
        currentHref: "/admin/plugins/discourse-post-voting",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
          },
        ],
      },
      {
        id: "policies",
        icon: "file-signature",
        currentHref: "/admin/plugins/discourse-policy",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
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
            href: "/admin/config/analytics-and-seo",
          },
          {
            id: "crawlers",
            href: "/admin/config/analytics-and-seo",
          },
          {
            id: "permalinks",
            hasSettings: true,
            route: "adminPermalinks",
            covers: ["adminPermalinks.settings"],
          },
          {
            id: "robots-txt",
            route: "adminCustomizeRobotsTxt",
          },
        ],
      },
    ],
  },
  {
    id: "collaborate",
    icon: "handshake",
    items: [
      {
        id: "boards",
        icon: "table-columns",
        currentHref: "/admin/site_settings/category/all_results?filter=boards",
        tabs: [
          {
            id: "boards",
            hasSettings: true,
          },
          {
            id: "settings",
            href: "/admin/site_settings/category/all_results?filter=boards",
          },
        ],
        isNew: true,
      },
      {
        id: "assign",
        icon: "user-tag",
        currentHref: "/admin/plugins/discourse-assign",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
          },
        ],
      },
      {
        id: "workflows",
        icon: "code-branch",
        currentHref: "/admin/plugins/discourse-workflows",
        tabs: [
          {
            id: "workflows",
            hasSettings: true,
          },
          {
            id: "executions",
            href: "/admin/plugins/discourse-workflows",
          },
          {
            id: "variables",
            href: "/admin/plugins/discourse-workflows",
          },
          {
            id: "credentials",
            href: "/admin/plugins/discourse-workflows",
          },
          {
            id: "data-tables",
            href: "/admin/plugins/discourse-workflows",
          },
          {
            id: "templates",
            href: "/admin/plugins/discourse-workflows",
          },
          {
            id: "settings",
            href: "/admin/plugins/discourse-workflows",
          },
        ],
        isNew: true,
      },
      {
        id: "automation",
        icon: "bolt",
        currentHref: "/admin/plugins/automation",
        tabs: [
          {
            id: "automations",
            hasSettings: true,
          },
          {
            id: "settings",
            href: "/admin/plugins/automation",
          },
        ],
      },
    ],
  },
  {
    id: "member-experience",
    icon: "face-smile",
    items: [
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
          },
          {
            id: "ai-translation",
            ai: true,
            hasSettings: true,
          },
        ],
      },
      {
        id: "search",
        icon: "magnifying-glass",
        currentHref: "/admin/site_settings/category/all_results?filter=search",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
            covers: ["adminConfig.search.settings"],
          },
          {
            id: "synonyms",
            href: "/admin/site_settings/category/all_results?filter=search",
          },
          {
            id: "ai-search",
            ai: true,
            hasSettings: true,
          },
        ],
      },
      {
        id: "presence",
        icon: "signal",
        currentHref:
          "/admin/site_settings/category/all_results?filter=presence",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
          },
        ],
      },
      {
        id: "follow",
        icon: "user-plus",
        currentHref: "/admin/plugins/discourse-follow",
        tabs: [
          {
            id: "settings",
            href: "/admin/plugins/discourse-follow",
          },
        ],
      },
    ],
  },
  {
    id: "writing",
    icon: "pen-nib",
    items: [
      {
        id: "composer",
        icon: "pen-to-square",
        currentHref:
          "/admin/site_settings/category/all_results?filter=composer",
        tabs: [
          {
            id: "formatting",
            hasSettings: true,
          },
          {
            id: "polls",
            hasSettings: true,
          },
          {
            id: "templates",
            hasSettings: true,
          },
          {
            id: "form-templates",
            route: "adminCustomizeFormTemplates",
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
          },
          {
            id: "gifs",
            hasSettings: true,
            covers: ["adminConfig.gifs.settings"],
          },
          {
            id: "reactions",
            hasSettings: true,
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
    id: "recognition",
    icon: "award",
    items: [
      {
        id: "badges",
        icon: "certificate",
        currentHref: "/admin/badges",
        tabs: [
          {
            id: "badges",
            route: "adminBadges",
          },
          {
            id: "groupings",
            route: "adminBadges",
          },
          {
            id: "settings",
            hasSettings: true,
            covers: ["adminBadges.settings"],
          },
        ],
      },
      {
        id: "gamification",
        icon: "trophy",
        currentHref: "/admin/plugins/discourse-gamification",
        tabs: [
          {
            id: "leaderboards",
            hasSettings: true,
          },
          {
            id: "settings",
            href: "/admin/plugins/discourse-gamification",
          },
        ],
      },
      {
        id: "rewind",
        icon: "clock-rotate-left",
        currentHref: "/admin/plugins/discourse-rewind",
        tabs: [
          {
            id: "settings",
            href: "/admin/plugins/discourse-rewind",
          },
        ],
        isNew: true,
      },
      {
        id: "anniversaries",
        icon: "cake-candles",
        currentHref:
          "/admin/site_settings/category/all_results?filter=anniversar",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
          },
        ],
      },
      {
        id: "discobot",
        icon: "robot",
        currentHref: "/admin/plugins/discourse-narrative-bot",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
          },
        ],
      },
    ],
  },
  {
    id: "people",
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
            moderator: true,
          },
          {
            id: "user-fields",
            route: "adminUserFields",
          },
          {
            id: "user-notes",
            hasSettings: true,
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
    ],
  },
  {
    id: "login-and-security",
    icon: "right-to-bracket",
    items: [
      {
        id: "login-and-authentication",
        icon: "unlock",
        currentHref: "/admin/config/login-and-authentication",
        tabs: [
          {
            id: "sign-up-and-login",
            hasSettings: true,
            covers: ["adminConfig.login", "adminConfig.login.settings"],
          },
          {
            id: "discourse-id",
            route: "adminConfig.login.discourse-id",
          },
          {
            id: "social-logins",
            hasSettings: true,
            route: "adminConfig.login.authenticators",
          },
          {
            id: "discourseconnect",
            hasSettings: true,
            covers: ["adminConfig.login.discourseconnect"],
          },
        ],
      },
      {
        id: "login-providers",
        icon: "key",
        currentHref: "/admin/config/login-and-authentication",
        tabs: [
          {
            id: "apple",
            hasSettings: true,
          },
          {
            id: "amazon",
            hasSettings: true,
          },
          {
            id: "microsoft",
            hasSettings: true,
          },
          {
            id: "oauth2",
            hasSettings: true,
            route: "adminConfig.login.plugin-tab",
            routeModels: ["oauth2"],
          },
          {
            id: "openid-connect",
            hasSettings: true,
            route: "adminConfig.login.plugin-tab",
            routeModels: ["oidc"],
          },
          {
            id: "lti",
            hasSettings: true,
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
          {
            id: "captcha",
            hasSettings: true,
          },
          {
            id: "captcha-test",
            href: "/admin/config/security",
          },
        ],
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
            href: "/review",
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
          {
            id: "ai-spam-detection",
            ai: true,
            href: "/admin/config/spam",
          },
        ],
      },
      {
        id: "posts-triage",
        icon: "filter",
        currentHref: "/admin/plugins/discourse-ai/ai-features",
        tabs: [
          {
            id: "settings",
            href: "/admin/plugins/discourse-ai/ai-features",
          },
        ],
        ai: true,
      },
      {
        id: "review-queue-suggestions",
        icon: "list-check",
        currentHref: "/admin/plugins/discourse-ai/ai-features",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
          },
        ],
        ai: true,
      },
    ],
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
            covers: ["admin.dashboard"],
            moderator: true,
          },
          {
            id: "traffic",
            href: "/admin/dashboard",
            moderator: true,
          },
          {
            id: "engagement",
            href: "/admin/dashboard",
            moderator: true,
          },
          {
            id: "search",
            href: "/admin/dashboard",
            moderator: true,
          },
          {
            id: "system",
            href: "/admin/dashboard",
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
            moderator: true,
          },
          {
            id: "settings",
            hasSettings: true,
            covers: ["adminReports.dashboardSettings"],
          },
        ],
        moderator: true,
      },
      {
        id: "data-explorer",
        icon: "chart-line",
        currentHref: "/admin/plugins/explorer",
        tabs: [
          {
            id: "queries",
            hasSettings: true,
          },
          {
            id: "settings",
            href: "/admin/plugins/explorer",
          },
        ],
      },
      {
        id: "sentiment-analysis",
        icon: "face-smile-beam",
        currentHref: "/admin/dashboard/sentiment",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
          },
        ],
        ai: true,
      },
    ],
  },
  {
    id: "ai",
    icon: "wand-magic-sparkles",
    items: [
      {
        id: "llms-and-usage",
        icon: "microchip",
        currentHref: "/admin/plugins/discourse-ai/ai-llms",
        tabs: [
          {
            id: "models",
            href: "/admin/plugins/discourse-ai/ai-llms",
          },
          {
            id: "credentials",
            href: "/admin/plugins/discourse-ai/ai-llms",
          },
          {
            id: "tools",
            href: "/admin/plugins/discourse-ai/ai-llms",
          },
          {
            id: "usage",
            href: "/admin/plugins/discourse-ai/ai-llms",
          },
          {
            id: "logs",
            href: "/admin/plugins/discourse-ai/ai-llms",
          },
          {
            id: "settings",
            hasSettings: true,
          },
        ],
      },
      {
        id: "ai-helper",
        icon: "wand-magic-sparkles",
        currentHref: "/admin/plugins/discourse-ai/ai-features",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
          },
        ],
      },
      {
        id: "automated-reports",
        icon: "file-invoice",
        currentHref:
          "/admin/site_settings/category/all_results?filter=ai_report",
        tabs: [
          {
            id: "settings",
            href: "/admin/site_settings/category/all_results?filter=ai_report",
          },
        ],
      },
      {
        id: "bot",
        icon: "robot",
        currentHref: "/admin/plugins/discourse-ai/ai-personas",
        tabs: [
          {
            id: "agents",
            hasSettings: true,
          },
          {
            id: "settings",
            href: "/admin/plugins/discourse-ai/ai-personas",
          },
        ],
      },
      {
        id: "concepts",
        icon: "lightbulb",
        currentHref: "/admin/site_settings/category/all_results?filter=concept",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
          },
        ],
        isNew: true,
      },
      {
        id: "embeddings",
        icon: "diagram-project",
        currentHref: "/admin/plugins/discourse-ai/ai-embeddings",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
          },
        ],
      },
      {
        id: "image-caption",
        icon: "image",
        currentHref:
          "/admin/site_settings/category/all_results?filter=ai_helper_image_caption",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
          },
        ],
      },
      {
        id: "ai-search",
        icon: "magnifying-glass",
        currentHref: "/admin/plugins/discourse-ai/ai-features",
        shortcut: true,
        canonicalItem: "search",
        canonicalSection: "member-experience",
        canonicalTab: "ai-search",
      },
      {
        id: "sentiment-and-emotion",
        icon: "face-grin-beam",
        currentHref:
          "/admin/site_settings/category/all_results?filter=sentiment",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
          },
        ],
      },
      {
        id: "summaries",
        icon: "list-ul",
        currentHref: "/admin/site_settings/category/all_results?filter=summar",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
          },
        ],
      },
      {
        id: "translation",
        icon: "language",
        currentHref: "/admin/config/localization",
        shortcut: true,
        canonicalItem: "localization",
        canonicalSection: "member-experience",
        canonicalTab: "ai-translation",
      },
      {
        id: "posts-triage",
        icon: "filter",
        currentHref: "/admin/plugins/discourse-ai/ai-features",
        shortcut: true,
        canonicalItem: "posts-triage",
        canonicalSection: "moderation",
      },
      {
        id: "review-queue-suggestions",
        icon: "list-check",
        currentHref: "/admin/plugins/discourse-ai/ai-features",
        shortcut: true,
        canonicalItem: "review-queue-suggestions",
        canonicalSection: "moderation",
      },
      {
        id: "spam-detection",
        icon: "robot",
        currentHref: "/admin/plugins/discourse-ai/ai-spam",
        shortcut: true,
        canonicalItem: "spam",
        canonicalSection: "moderation",
        canonicalTab: "ai-spam-detection",
      },
      {
        id: "sentiment-analysis",
        icon: "face-smile-beam",
        currentHref: "/admin/dashboard/sentiment",
        shortcut: true,
        canonicalItem: "sentiment-analysis",
        canonicalSection: "analytics",
      },
      {
        id: "discord-integration",
        icon: "discord",
        currentHref: "/admin/site_settings/category/all_results?filter=discord",
        shortcut: true,
        canonicalItem: "discord-integration",
        canonicalSection: "integrations",
      },
    ],
  },
  {
    id: "integrations",
    icon: "plug",
    items: [
      {
        id: "chat-integrations",
        icon: "comments",
        currentHref: "/admin/plugins/chat-integration",
        tabs: [
          {
            id: "providers",
            hasSettings: true,
          },
          {
            id: "settings",
            href: "/admin/plugins/chat-integration",
          },
        ],
      },
      {
        id: "discord-integration",
        icon: "discord",
        currentHref: "/admin/site_settings/category/all_results?filter=discord",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
          },
        ],
        ai: true,
      },
      {
        id: "github",
        icon: "github",
        currentHref: "/admin/plugins/discourse-github",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
          },
        ],
      },
      {
        id: "patreon",
        icon: "patreon",
        currentHref: "/admin/plugins/discourse-patreon",
        tabs: [
          {
            id: "filters",
            hasSettings: true,
          },
          {
            id: "settings",
            href: "/admin/plugins/discourse-patreon",
          },
        ],
      },
      {
        id: "salesforce",
        icon: "salesforce",
        currentHref:
          "/admin/site_settings/category/all_results?filter=salesforce",
        tabs: [
          {
            id: "settings",
            href: "/admin/site_settings/category/all_results?filter=salesforce",
          },
        ],
      },
      {
        id: "zendesk",
        icon: "headset",
        currentHref: "/admin/site_settings/category/all_results?filter=zendesk",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
          },
        ],
      },
      {
        id: "rss-polling",
        icon: "rss",
        currentHref: "/admin/plugins/rss_polling",
        tabs: [
          {
            id: "feeds",
            hasSettings: true,
          },
          {
            id: "settings",
            href: "/admin/plugins/rss_polling",
          },
        ],
      },
    ],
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
          },
        ],
      },
      {
        id: "mcp-server",
        icon: "plug",
        currentHref: "/admin/site_settings/category/all_results?filter=mcp",
        tabs: [
          {
            id: "capabilities",
            route: "adminConfig.mcp.capabilities",
            covers: ["adminConfig.mcp.index"],
          },
          {
            id: "access",
            route: "adminConfig.mcp.access",
          },
          {
            id: "oauth-clients",
            route: "adminConfig.mcp.clients",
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
          },
          {
            id: "posts-and-topics",
            route: "adminEmbedding.postsAndTopics",
          },
          {
            id: "crawlers",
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
          {
            id: "styleguide",
            hasSettings: true,
            href: "/styleguide",
          },
        ],
      },
      {
        id: "rate-limits",
        icon: "rocket",
        currentHref:
          "/admin/site_settings/category/all_results?filter=rate_limit",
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
    id: "monetization",
    icon: "coins",
    items: [
      {
        id: "ads",
        icon: "rectangle-ad",
        currentHref: "/admin/plugins/adplugin",
        tabs: [
          {
            id: "ad-slots",
            hasSettings: true,
          },
          {
            id: "house-ads",
            href: "/admin/plugins/adplugin",
          },
          {
            id: "dfp-gam",
            href: "/admin/plugins/adplugin",
          },
          {
            id: "settings",
            href: "/admin/plugins/adplugin",
          },
        ],
      },
      {
        id: "affiliate",
        icon: "tag",
        currentHref: "/admin/plugins/discourse-affiliate",
        tabs: [
          {
            id: "settings",
            hasSettings: true,
          },
        ],
      },
      {
        id: "subscriptions",
        icon: "credit-card",
        currentHref: "/admin/plugins/discourse-subscriptions",
        tabs: [
          {
            id: "products",
            hasSettings: true,
          },
          {
            id: "coupons",
            href: "/admin/plugins/discourse-subscriptions",
          },
          {
            id: "subscriptions",
            href: "/admin/plugins/discourse-subscriptions",
          },
          {
            id: "settings",
            href: "/admin/plugins/discourse-subscriptions",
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
        currentHref: "/admin/site_settings",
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
        currentHref: "/admin/dashboard",
        tabs: [
          {
            id: "settings",
            route: "adminProblemChecks",
          },
        ],
      },
    ],
  },
];
