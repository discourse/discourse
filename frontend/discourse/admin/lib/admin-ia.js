// Spike: generated from the admin IA handoff (data/structure.json, artifact 401 v10).
// `currentHref` is the closest admin page that exists today. Read it through
// admin-ia-registry.js, which adds plugin features.

export const ADMIN_IA_SECTIONS = [
  {
    id: "your-site",
    name: "Your site",
    icon: "globe",
    description:
      "Your site's identity, hosting account, updates, email and support.",
    items: [
      {
        id: "about-your-site",
        name: "About your site",
        icon: "circle-info",
        description: "Name, description, contact details and the About page.",
        currentHref: "/admin/config/about",
        tabs: [
          {
            id: "general",
            name: "General",
            hasSettings: true,
            route: "adminConfig.about",
          },
          {
            id: "legal",
            name: "Legal",
            hasSettings: true,
            covers: ["adminConfig.legal.settings"],
          },
          {
            id: "site-admin",
            name: "Site admin",
            hasSettings: true,
            route: "adminConfig.siteAdmin",
          },
        ],
      },
      {
        id: "setup-wizard",
        name: "Setup wizard",
        icon: "wand-magic",
        description:
          "Walk through the basics again, or restyle the site with the design wizard.",
        currentHref: "/wizard",
        tabs: [
          {
            id: "setup-wizard",
            name: "Setup wizard",
            href: "/wizard",
          },
          {
            id: "design-wizard",
            name: "Design wizard",
            href: "/wizard",
          },
        ],
      },
      {
        id: "manage-account",
        name: "Manage account",
        icon: "id-card",
        description: "Your plan, billing and hosting account.",
        currentHref: "/admin/section/account",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            route: "adminSection.account",
          },
        ],
      },
      {
        id: "support",
        name: "Support",
        icon: "life-ring",
        description: "Get help from the Discourse team.",
        currentHref: "/admin/section/account",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            route: "adminSection.account",
          },
        ],
      },
      {
        id: "updates",
        name: "Updates",
        icon: "arrows-rotate",
        description:
          "What's new in Discourse, what's coming, and when your site gets it.",
        currentHref: "/admin/whats-new",
        tabs: [
          {
            id: "what-s-new",
            name: "What's new",
            route: "admin.whatsNew",
            moderator: true,
          },
          {
            id: "upcoming-changes",
            name: "Upcoming changes",
            route: "adminConfig.upcomingChanges",
          },
          {
            id: "experimental",
            name: "Experimental",
            hasSettings: true,
            covers: ["adminConfig.experimental.settings"],
          },
          {
            id: "manage-updates",
            name: "Manage updates",
            route: "adminSection.account",
          },
        ],
        moderator: true,
      },
      {
        id: "email-settings",
        name: "Email settings",
        icon: "gear",
        description: "Sending, incoming mail and how emails look.",
        currentHref: "/admin/email",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
            covers: ["adminEmail"],
          },
          {
            id: "server",
            name: "Server",
            route: "adminEmail.serverSettings",
          },
          {
            id: "incoming",
            name: "Incoming",
            href: "/admin/email",
          },
          {
            id: "appearance",
            name: "Appearance",
            route: "adminCustomizeEmailStyle",
            covers: ["adminCustomizeEmailStyle.edit"],
          },
          {
            id: "templates",
            name: "Templates",
            route: "adminEmailTemplates",
          },
          {
            id: "preview",
            name: "Preview",
            route: "adminEmail.previewDigest",
          },
          {
            id: "advanced-test",
            name: "Advanced test",
            route: "adminEmail.advancedTest",
          },
        ],
      },
    ],
  },
  {
    id: "appearance",
    name: "Appearance",
    icon: "paintbrush",
    description: "Make the site look and feel like yours.",
    items: [
      {
        id: "themes-and-components",
        name: "Themes & components",
        icon: "paintbrush",
        description:
          "Install, switch and edit themes and the components that extend them.",
        currentHref: "/admin/customize/themes",
        tabs: [
          {
            id: "themes",
            name: "Themes",
            route: "adminConfig.customize.themes",
          },
          {
            id: "components",
            name: "Components",
            route: "adminConfig.customize.components",
          },
          {
            id: "theme-site-settings",
            name: "Theme site settings",
            route: "adminConfig.customize.themeSiteSettings",
          },
        ],
      },
      {
        id: "branding",
        name: "Branding",
        icon: "palette",
        description:
          "Logo, fonts and colours, previously three separate links.",
        currentHref: "/admin/config/logo",
        tabs: [
          {
            id: "logo",
            name: "Logo",
            hasSettings: true,
            covers: ["adminConfig.logo"],
          },
          {
            id: "fonts",
            name: "Fonts",
            hasSettings: true,
            route: "adminConfig.fonts",
          },
          {
            id: "color-palettes",
            name: "Color palettes",
            route: "adminConfig.colorPalettes",
          },
        ],
      },
      {
        id: "interface-and-layout",
        name: "Interface & layout",
        icon: "table-cells",
        description: "Homepage, topic list and post layout options.",
        currentHref: "/admin/config/interface",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
            covers: ["adminConfig.interface"],
          },
        ],
      },
      {
        id: "navigation",
        name: "Navigation",
        icon: "diagram-project",
        description: "Sidebar, header and navigation menu defaults.",
        currentHref: "/admin/config/navigation",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
            covers: ["adminConfig.navigation.settings"],
          },
        ],
      },
      {
        id: "welcome-banner",
        name: "Welcome banner",
        icon: "sign-hanging",
        description: "Greet visitors at the top of the homepage.",
        currentHref: "/admin/config/welcome-banner",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            route: "adminConfig.adminWelcomeBanner",
          },
        ],
      },
    ],
  },
  {
    id: "talk-together",
    name: "Talk together",
    icon: "comments",
    description:
      "Real-time and threaded ways for members to meet, chat and respond.",
    items: [
      {
        id: "discussion",
        name: "Discussion",
        icon: "comment-dots",
        description:
          "Topics, categories and tags: the core of every Discourse community, and the rules that shape posts.",
        currentHref: "/admin/config/content",
        tabs: [
          {
            id: "posting",
            name: "Posting",
            description:
              "Posting rules and limits, sharing, and the stats and thresholds that decide what's popular.",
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
            name: "Categories",
            description: "Create, arrange and secure categories.",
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
            name: "Tags",
            description:
              "Tag topics, set up tag groups and decide who can tag.",
            hasSettings: true,
            href: "/tag_groups",
            covers: ["adminConfig.content.categoriesAndTags"],
          },
        ],
      },
      {
        id: "chat",
        name: "Chat",
        icon: "comment",
        description:
          "Real-time channels and direct messages that sit right alongside your topics.",
        currentHref: "/admin/plugins/chat",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
          },
          {
            id: "incoming-webhooks",
            name: "Incoming webhooks",
            href: "/admin/plugins/chat",
          },
        ],
      },
      {
        id: "live",
        name: "Live",
        icon: "video",
        description:
          "Voice and video rooms members can drop into without leaving your site.",
        currentHref: "/admin/site_settings/category/all_results?filter=live",
        tabs: [
          {
            id: "live-rooms",
            name: "Live rooms",
            hasSettings: true,
          },
          {
            id: "recordings",
            name: "Recordings",
            href: "/admin/site_settings/category/all_results?filter=live",
          },
          {
            id: "reports",
            name: "Reports",
            href: "/admin/site_settings/category/all_results?filter=live",
          },
          {
            id: "settings",
            name: "Settings",
            href: "/admin/site_settings/category/all_results?filter=live",
          },
        ],
        isNew: true,
      },
      {
        id: "events",
        name: "Events",
        icon: "calendar-days",
        description:
          "Add events to topics, collect RSVPs and show everything on a calendar.",
        currentHref: "/admin/plugins/discourse-calendar",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
          },
          {
            id: "holidays",
            name: "Holidays",
            href: "/admin/plugins/discourse-calendar",
          },
        ],
      },
    ],
  },
  {
    id: "organize-and-publish",
    name: "Organize and publish",
    icon: "book-open",
    description:
      "Turn conversations into answers, docs, plans and posts people can find again.",
    items: [
      {
        id: "documentation",
        name: "Documentation",
        icon: "book",
        description:
          "Turn categories into structured docs with their own sidebar and table of contents.",
        currentHref: "/admin/plugins/discourse-doc-categories",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
          },
        ],
      },
      {
        id: "solved",
        name: "Solved",
        icon: "square-check",
        description:
          "Mark the reply that answered a question, so the next person finds it fast.",
        currentHref: "/admin/plugins/discourse-solved",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
          },
        ],
      },
      {
        id: "topic-voting",
        name: "Topic Voting",
        icon: "check-to-slot",
        description:
          "Let members vote on ideas and feature requests in the categories you choose.",
        currentHref: "/admin/plugins/discourse-topic-voting",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
          },
        ],
      },
      {
        id: "blog",
        name: "Blog",
        icon: "newspaper",
        description:
          "Publish posts and announcements with discussion built in underneath.",
        currentHref: "/admin/site_settings/category/all_results?filter=blog",
        tabs: [
          {
            id: "blogs",
            name: "Blogs",
            hasSettings: true,
          },
          {
            id: "themes",
            name: "Themes",
            href: "/admin/site_settings/category/all_results?filter=blog",
          },
          {
            id: "settings",
            name: "Settings",
            href: "/admin/site_settings/category/all_results?filter=blog",
          },
        ],
      },
      {
        id: "post-voting",
        name: "Post voting",
        icon: "arrow-up-wide-short",
        description: "Q&A-style topics where the best answers rise to the top.",
        currentHref: "/admin/plugins/discourse-post-voting",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
          },
        ],
      },
      {
        id: "policies",
        name: "Policies",
        icon: "file-signature",
        description:
          "Ask members to read and accept policies, and see who has.",
        currentHref: "/admin/plugins/discourse-policy",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
          },
        ],
      },
      {
        id: "tracking-and-seo",
        name: "Tracking & SEO",
        icon: "chart-pie",
        description:
          "Analytics tags, search engine indexing, crawlers, robots.txt and redirects for old URLs.",
        currentHref: "/admin/config/analytics-and-seo",
        tabs: [
          {
            id: "analytics",
            name: "Analytics",
            hasSettings: true,
            covers: ["adminAnalytics"],
          },
          {
            id: "search-engines",
            name: "Search engines",
            href: "/admin/config/analytics-and-seo",
          },
          {
            id: "crawlers",
            name: "Crawlers",
            href: "/admin/config/analytics-and-seo",
          },
          {
            id: "permalinks",
            name: "Permalinks",
            hasSettings: true,
            route: "adminPermalinks",
            covers: ["adminPermalinks.settings"],
          },
          {
            id: "robots-txt",
            name: "Robots.txt",
            route: "adminCustomizeRobotsTxt",
          },
        ],
      },
    ],
  },
  {
    id: "collaborate",
    name: "Collaborate",
    icon: "handshake",
    description:
      "Help your team plan, own and automate the work of running a community.",
    items: [
      {
        id: "boards",
        name: "Boards",
        icon: "table-columns",
        description:
          "Plan work on kanban-style boards with drag-and-drop cards and per-board access.",
        currentHref: "/admin/site_settings/category/all_results?filter=boards",
        tabs: [
          {
            id: "boards",
            name: "Boards",
            hasSettings: true,
          },
          {
            id: "settings",
            name: "Settings",
            href: "/admin/site_settings/category/all_results?filter=boards",
          },
        ],
        isNew: true,
      },
      {
        id: "assign",
        name: "Assign",
        icon: "user-tag",
        description:
          "Give topics and posts an owner, a person or a group, so nothing slips through.",
        currentHref: "/admin/plugins/discourse-assign",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
          },
        ],
      },
      {
        id: "workflows",
        name: "Workflows",
        icon: "code-branch",
        description:
          "Automate your community with visual, event-driven workflows.",
        currentHref: "/admin/plugins/discourse-workflows",
        tabs: [
          {
            id: "workflows",
            name: "Workflows",
            hasSettings: true,
          },
          {
            id: "executions",
            name: "Executions",
            href: "/admin/plugins/discourse-workflows",
          },
          {
            id: "variables",
            name: "Variables",
            href: "/admin/plugins/discourse-workflows",
          },
          {
            id: "credentials",
            name: "Credentials",
            href: "/admin/plugins/discourse-workflows",
          },
          {
            id: "data-tables",
            name: "Data tables",
            href: "/admin/plugins/discourse-workflows",
          },
          {
            id: "templates",
            name: "Templates",
            href: "/admin/plugins/discourse-workflows",
          },
          {
            id: "settings",
            name: "Settings",
            href: "/admin/plugins/discourse-workflows",
          },
        ],
        isNew: true,
      },
      {
        id: "automation",
        name: "Automation",
        icon: "bolt",
        description:
          "Ready-made scripts that run on triggers, like auto-tagging or closing old topics.",
        currentHref: "/admin/plugins/automation",
        tabs: [
          {
            id: "automations",
            name: "Automations",
            hasSettings: true,
          },
          {
            id: "settings",
            name: "Settings",
            href: "/admin/plugins/automation",
          },
        ],
      },
    ],
  },
  {
    id: "member-experience",
    name: "Member experience",
    icon: "face-smile",
    description:
      "What members see, read in their language, find and get notified about.",
    items: [
      {
        id: "notifications",
        name: "Notifications",
        icon: "bell",
        description:
          "Default notification, digest and summary behaviour for members.",
        currentHref: "/admin/config/notifications",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
            covers: ["adminConfig.notifications.settings"],
          },
        ],
      },
      {
        id: "user-defaults",
        name: "User defaults",
        icon: "circle-user",
        description:
          "The preferences new members start with, like notifications and interface options.",
        currentHref: "/admin/config/user-defaults",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
            covers: ["adminConfig.userDefaults.settings"],
          },
        ],
      },
      {
        id: "localization",
        name: "Localization",
        icon: "globe",
        description:
          "Default language, translations and every piece of text on your site.",
        currentHref: "/admin/config/localization",
        tabs: [
          {
            id: "languages",
            name: "Languages",
            hasSettings: true,
            covers: ["adminConfig.localization.settings"],
          },
          {
            id: "site-texts",
            name: "Site texts",
            route: "adminSiteText",
          },
          {
            id: "ai-translation",
            name: "AI translation",
            description:
              "Translate posts so everyone can read them in their own language.",
            ai: true,
            hasSettings: true,
          },
        ],
      },
      {
        id: "search",
        name: "Search",
        icon: "magnifying-glass",
        description: "How search ranks, tokenizes and shows results.",
        currentHref: "/admin/site_settings/category/all_results?filter=search",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
            covers: ["adminConfig.search.settings"],
          },
          {
            id: "synonyms",
            name: "Synonyms",
            href: "/admin/site_settings/category/all_results?filter=search",
          },
          {
            id: "ai-search",
            name: "AI search",
            description: "AI-powered search that understands what people mean.",
            ai: true,
            hasSettings: true,
          },
        ],
      },
      {
        id: "presence",
        name: "Presence",
        icon: "signal",
        description: "Show who's online and who's replying right now.",
        currentHref:
          "/admin/site_settings/category/all_results?filter=presence",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
          },
        ],
      },
      {
        id: "follow",
        name: "Follow",
        icon: "user-plus",
        description: "Let members follow each other and see their activity.",
        currentHref: "/admin/plugins/discourse-follow",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            href: "/admin/plugins/discourse-follow",
          },
        ],
      },
    ],
  },
  {
    id: "writing",
    name: "Writing",
    icon: "pen-nib",
    description:
      "What members can do when they write: the composer, emoji and reactions, uploads and link previews.",
    items: [
      {
        id: "composer",
        name: "Composer",
        icon: "pen-to-square",
        description:
          "What members can do when they write: formatting extras, polls and templates.",
        currentHref:
          "/admin/site_settings/category/all_results?filter=composer",
        tabs: [
          {
            id: "formatting",
            name: "Formatting",
            description:
              "Extras for the composer: math, footnotes, spoilers, checklists, details, local dates and more.",
            hasSettings: true,
          },
          {
            id: "polls",
            name: "Polls",
            description: "Let members add polls to their posts.",
            hasSettings: true,
          },
          {
            id: "templates",
            name: "Templates",
            description: "Reusable replies and topic formats.",
            hasSettings: true,
          },
          {
            id: "form-templates",
            name: "Form templates",
            description: "Structured forms for new topics.",
            route: "adminCustomizeFormTemplates",
          },
        ],
      },
      {
        id: "emoji-and-reactions",
        name: "Emoji & reactions",
        icon: "face-grin-hearts",
        description:
          "Emoji, GIFs and reactions: the ways members express themselves.",
        currentHref: "/admin/config/emoji",
        tabs: [
          {
            id: "emoji",
            name: "Emoji",
            description: "Emoji sets and custom emoji.",
            hasSettings: true,
            route: "adminEmojis",
            covers: ["adminEmojis.settings"],
          },
          {
            id: "gifs",
            name: "GIFs",
            description: "Search and insert GIFs from the composer.",
            hasSettings: true,
            covers: ["adminConfig.gifs.settings"],
          },
          {
            id: "reactions",
            name: "Reactions",
            description: "Let members respond with more than a like.",
            hasSettings: true,
          },
        ],
      },
      {
        id: "uploads-and-previews",
        name: "Uploads & previews",
        icon: "file-image",
        description:
          "File uploads and the rich previews shown for pasted links.",
        currentHref: "/admin/config/files",
        tabs: [
          {
            id: "files",
            name: "Files",
            description: "Uploads, attachments and file types.",
            hasSettings: true,
            covers: ["adminConfig.files.settings"],
          },
          {
            id: "onebox",
            name: "Onebox",
            description: "Rich previews for pasted links.",
            hasSettings: true,
            covers: ["adminConfig.onebox.settings"],
          },
        ],
      },
    ],
  },
  {
    id: "recognition",
    name: "Recognition",
    icon: "award",
    description:
      "Celebrate members: badges, leaderboards, anniversaries, yearly recaps and a friendly guide bot.",
    items: [
      {
        id: "badges",
        name: "Badges",
        icon: "certificate",
        description:
          "Recognize members when they reach milestones or help others.",
        currentHref: "/admin/badges",
        tabs: [
          {
            id: "badges",
            name: "Badges",
            route: "adminBadges",
          },
          {
            id: "groupings",
            name: "Groupings",
            route: "adminBadges",
          },
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
            covers: ["adminBadges.settings"],
          },
        ],
      },
      {
        id: "gamification",
        name: "Gamification",
        icon: "trophy",
        description:
          "See who is most active and celebrate top contributors on leaderboards.",
        currentHref: "/admin/plugins/discourse-gamification",
        tabs: [
          {
            id: "leaderboards",
            name: "Leaderboards",
            hasSettings: true,
          },
          {
            id: "settings",
            name: "Settings",
            href: "/admin/plugins/discourse-gamification",
          },
        ],
      },
      {
        id: "rewind",
        name: "Rewind",
        icon: "clock-rotate-left",
        description:
          "A yearly recap that shows each member their year in your community.",
        currentHref: "/admin/plugins/discourse-rewind",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            href: "/admin/plugins/discourse-rewind",
          },
        ],
        isNew: true,
      },
      {
        id: "anniversaries",
        name: "Anniversaries",
        icon: "cake-candles",
        description: "Celebrate members' birthdays and join anniversaries.",
        currentHref:
          "/admin/site_settings/category/all_results?filter=anniversar",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
          },
        ],
      },
      {
        id: "discobot",
        name: "Discobot",
        icon: "robot",
        description:
          "A friendly bot that teaches new members how to use the forum.",
        currentHref: "/admin/plugins/discourse-narrative-bot",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
          },
        ],
      },
    ],
  },
  {
    id: "people",
    name: "People",
    icon: "users",
    description:
      "Members and groups: who they are, what they can see, and how they find each other.",
    items: [
      {
        id: "users",
        name: "Users",
        icon: "users",
        description: "Browse, search and manage member accounts.",
        currentHref: "/admin/users/list/active",
        tabs: [
          {
            id: "all-users",
            name: "All users",
            description: "Browse, search and manage member accounts.",
            route: "adminUsersList.show",
            routeModels: ["active"],
            covers: ["adminUsers", "adminUsersList.show"],
            moderator: true,
          },
          {
            id: "user-fields",
            name: "User fields",
            description:
              "Extra profile fields members fill in when they sign up or edit their profile.",
            route: "adminUserFields",
          },
          {
            id: "user-notes",
            name: "User notes",
            description: "Private notes staff can leave on a member's profile.",
            hasSettings: true,
          },
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
            covers: ["adminUsers.settings"],
          },
        ],
        moderator: true,
      },
      {
        id: "groups",
        name: "Groups",
        icon: "user-group",
        description: "Organize members into groups and grant access together.",
        currentHref: "/admin/groups",
        tabs: [
          {
            id: "all-groups",
            name: "All groups",
            description:
              "Organize members into groups and grant access together.",
            route: "adminGroups",
            moderator: true,
          },
          {
            id: "group-permissions",
            name: "Group permissions",
            description:
              "See what each group can see, create and reply to across your categories.",
            hasSettings: true,
            covers: ["adminConfig.groupPermissions.settings"],
          },
          {
            id: "settings",
            name: "Settings",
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
    name: "Login & security",
    icon: "right-to-bracket",
    description:
      "Decide how people sign up and log in, and keep bad actors out.",
    items: [
      {
        id: "login-and-authentication",
        name: "Login & authentication",
        icon: "unlock",
        description:
          "Sign-up rules, approvals and the built-in providers like Google, GitHub and Discord.",
        currentHref: "/admin/config/login-and-authentication",
        tabs: [
          {
            id: "sign-up-and-login",
            name: "Sign-up & login",
            hasSettings: true,
            covers: ["adminConfig.login", "adminConfig.login.settings"],
          },
          {
            id: "discourse-id",
            name: "Discourse ID",
            route: "adminConfig.login.discourse-id",
          },
          {
            id: "social-logins",
            name: "Social logins",
            hasSettings: true,
            route: "adminConfig.login.authenticators",
          },
          {
            id: "discourseconnect",
            name: "DiscourseConnect",
            hasSettings: true,
            covers: ["adminConfig.login.discourseconnect"],
          },
        ],
      },
      {
        id: "login-providers",
        name: "Login providers",
        icon: "key",
        description:
          "Third-party identity providers. Each one is a tab with its own on/off switch.",
        currentHref: "/admin/config/login-and-authentication",
        tabs: [
          {
            id: "apple",
            name: "Apple",
            description: "Sign in with Apple.",
            hasSettings: true,
          },
          {
            id: "amazon",
            name: "Amazon",
            description: "Sign in with an Amazon account.",
            hasSettings: true,
          },
          {
            id: "microsoft",
            name: "Microsoft",
            description: "Sign in with Microsoft and Entra ID accounts.",
            hasSettings: true,
          },
          {
            id: "oauth2",
            name: "OAuth2",
            description: "Connect any OAuth2 identity provider.",
            hasSettings: true,
            route: "adminConfig.login.plugin-tab",
            routeModels: ["oauth2"],
          },
          {
            id: "openid-connect",
            name: "OpenID Connect",
            description:
              "Use your own OpenID Connect provider for single sign-on.",
            hasSettings: true,
            route: "adminConfig.login.plugin-tab",
            routeModels: ["oidc"],
          },
          {
            id: "lti",
            name: "LTI",
            description: "Launch Discourse from your learning platform.",
            hasSettings: true,
          },
        ],
      },
      {
        id: "security",
        name: "Security",
        icon: "lock",
        description:
          "Passwords, two-factor, sessions, CORS and other protections.",
        currentHref: "/admin/config/security",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
            covers: ["adminConfig.security.settings"],
          },
          {
            id: "captcha",
            name: "Captcha",
            description: "Ask for a captcha at sign-up and login.",
            hasSettings: true,
          },
          {
            id: "captcha-test",
            name: "Captcha test",
            href: "/admin/config/security",
          },
        ],
      },
      {
        id: "logs-and-screening",
        name: "Logs & screening",
        icon: "user-shield",
        description:
          "Staff action logs, and emails, IPs and URLs you've screened out.",
        currentHref: "/admin/logs/staff_action_logs",
        tabs: [
          {
            id: "staff-actions",
            name: "Staff actions",
            route: "adminLogs.staffActionLogs",
            covers: ["adminLogs"],
            moderator: true,
          },
          {
            id: "screened-emails",
            name: "Screened emails",
            route: "adminLogs.screenedEmails",
            moderator: true,
          },
          {
            id: "screened-ips",
            name: "Screened IPs",
            route: "adminLogs.screenedIpAddresses",
            moderator: true,
          },
          {
            id: "screened-urls",
            name: "Screened URLs",
            route: "adminLogs.screenedUrls",
            moderator: true,
          },
          {
            id: "search-logs",
            name: "Search logs",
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
    name: "Moderation",
    icon: "shield-halved",
    description:
      "Keep conversations healthy, with help from your team and from AI.",
    items: [
      {
        id: "review",
        name: "Review",
        icon: "flag",
        description:
          "One queue for flagged posts, new users and anything waiting on approval.",
        currentHref: "/review",
        tabs: [
          {
            id: "queue",
            name: "Queue",
            route: "review",
            moderator: true,
          },
          {
            id: "settings",
            name: "Settings",
            href: "/review",
          },
        ],
        moderator: true,
      },
      {
        id: "moderation",
        name: "Moderation",
        icon: "gavel",
        description: "Flags, silencing, suspensions and who can moderate.",
        currentHref: "/admin/config/flags",
        tabs: [
          {
            id: "flags",
            name: "Flags",
            route: "adminConfig.flags.index",
            covers: ["adminConfig.flags"],
          },
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
            covers: ["adminConfig.flags.settings"],
          },
        ],
      },
      {
        id: "watched-words",
        name: "Watched words",
        icon: "eye",
        description: "Block, censor, flag or replace words automatically.",
        currentHref: "/admin/customize/watched_words",
        tabs: [
          {
            id: "block",
            name: "Block",
            route: "adminWatchedWords.action",
            routeModels: ["block"],
            covers: ["adminWatchedWords"],
            moderator: true,
          },
          {
            id: "censor",
            name: "Censor",
            route: "adminWatchedWords.action",
            routeModels: ["censor"],
            moderator: true,
          },
          {
            id: "require-approval",
            name: "Require approval",
            route: "adminWatchedWords.action",
            routeModels: ["require_approval"],
            moderator: true,
          },
          {
            id: "flag",
            name: "Flag",
            route: "adminWatchedWords.action",
            routeModels: ["flag"],
            moderator: true,
          },
          {
            id: "replace",
            name: "Replace",
            route: "adminWatchedWords.action",
            routeModels: ["replace"],
            moderator: true,
          },
          {
            id: "link",
            name: "Link",
            route: "adminWatchedWords.action",
            routeModels: ["link"],
            moderator: true,
          },
          {
            id: "tag",
            name: "Tag",
            route: "adminWatchedWords.action",
            routeModels: ["tag"],
            moderator: true,
          },
          {
            id: "silence",
            name: "Silence",
            route: "adminWatchedWords.action",
            routeModels: ["silence"],
            moderator: true,
          },
        ],
        moderator: true,
      },
      {
        id: "trust-levels",
        name: "Trust levels",
        icon: "user-shield",
        description: "Give members more abilities as they take part.",
        currentHref: "/admin/config/trust-levels",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
            covers: ["adminConfig.trustLevels.settings"],
          },
        ],
      },
      {
        id: "spam",
        name: "Spam",
        icon: "robot",
        description: "Spam settings and AI spam detection, now in one place.",
        currentHref: "/admin/config/spam",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
            covers: ["adminConfig.spam.settings"],
          },
          {
            id: "ai-spam-detection",
            name: "AI spam detection",
            description: "Catch spam from new members before anyone sees it.",
            ai: true,
            href: "/admin/config/spam",
          },
        ],
      },
      {
        id: "posts-triage",
        name: "Posts triage",
        icon: "filter",
        description: "Let AI tag, categorize or flag new posts.",
        currentHref: "/admin/plugins/discourse-ai/ai-features",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            href: "/admin/plugins/discourse-ai/ai-features",
          },
        ],
        ai: true,
      },
      {
        id: "review-queue-suggestions",
        name: "Review queue suggestions",
        icon: "list-check",
        description: "AI suggests an action for each item in the review queue.",
        currentHref: "/admin/plugins/discourse-ai/ai-features",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
          },
        ],
        ai: true,
      },
    ],
  },
  {
    id: "analytics",
    name: "Analytics",
    icon: "chart-line",
    description: "See how your community is doing and dig into the numbers.",
    items: [
      {
        id: "dashboard",
        name: "Dashboard",
        icon: "gauge-high",
        description: "Key numbers and trends for your site at a glance.",
        currentHref: "/admin/dashboard",
        tabs: [
          {
            id: "highlights",
            name: "Highlights",
            route: "adminDashboard",
            covers: ["admin.dashboard"],
            moderator: true,
          },
          {
            id: "traffic",
            name: "Traffic",
            href: "/admin/dashboard",
            moderator: true,
          },
          {
            id: "engagement",
            name: "Engagement",
            href: "/admin/dashboard",
            moderator: true,
          },
          {
            id: "search",
            name: "Search",
            href: "/admin/dashboard",
            moderator: true,
          },
          {
            id: "system",
            name: "System",
            href: "/admin/dashboard",
            moderator: true,
          },
        ],
        moderator: true,
      },
      {
        id: "reports",
        name: "Reports",
        icon: "chart-bar",
        description:
          "Detailed reports on members, content, engagement and moderation.",
        currentHref: "/admin/reports",
        tabs: [
          {
            id: "reports",
            name: "Reports",
            route: "adminReports",
            moderator: true,
          },
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
            covers: ["adminReports.dashboardSettings"],
          },
        ],
        moderator: true,
      },
      {
        id: "data-explorer",
        name: "Data Explorer",
        icon: "chart-line",
        description: "Run SQL queries and share reports about your community.",
        currentHref: "/admin/plugins/explorer",
        tabs: [
          {
            id: "queries",
            name: "Queries",
            hasSettings: true,
          },
          {
            id: "settings",
            name: "Settings",
            href: "/admin/plugins/explorer",
          },
        ],
      },
      {
        id: "sentiment-analysis",
        name: "Sentiment analysis",
        icon: "face-smile-beam",
        description: "Track the mood of conversations over time.",
        currentHref: "/admin/dashboard/sentiment",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
          },
        ],
        ai: true,
      },
    ],
  },
  {
    id: "ai",
    name: "AI",
    icon: "wand-magic-sparkles",
    description:
      "Summaries, smarter search, writing helpers and AI agents across your site.",
    items: [
      {
        id: "llms-and-usage",
        name: "LLMs & usage",
        icon: "microchip",
        description:
          "The language models your AI features use, and what they cost.",
        currentHref: "/admin/plugins/discourse-ai/ai-llms",
        tabs: [
          {
            id: "models",
            name: "Models",
            href: "/admin/plugins/discourse-ai/ai-llms",
          },
          {
            id: "credentials",
            name: "Credentials",
            href: "/admin/plugins/discourse-ai/ai-llms",
          },
          {
            id: "tools",
            name: "Tools",
            href: "/admin/plugins/discourse-ai/ai-llms",
          },
          {
            id: "usage",
            name: "Usage",
            href: "/admin/plugins/discourse-ai/ai-llms",
          },
          {
            id: "logs",
            name: "Logs",
            href: "/admin/plugins/discourse-ai/ai-llms",
          },
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
          },
        ],
      },
      {
        id: "ai-helper",
        name: "AI Helper",
        icon: "wand-magic-sparkles",
        description:
          "Help members proofread, translate and improve what they write.",
        currentHref: "/admin/plugins/discourse-ai/ai-features",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
          },
        ],
      },
      {
        id: "automated-reports",
        name: "Automated reports",
        icon: "file-invoice",
        description:
          "Scheduled AI reports on what's happening in your community.",
        currentHref:
          "/admin/site_settings/category/all_results?filter=ai_report",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            href: "/admin/site_settings/category/all_results?filter=ai_report",
          },
        ],
      },
      {
        id: "bot",
        name: "Bot",
        icon: "robot",
        description: "AI agents members can chat with in PMs, chat and topics.",
        currentHref: "/admin/plugins/discourse-ai/ai-personas",
        tabs: [
          {
            id: "agents",
            name: "Agents",
            hasSettings: true,
          },
          {
            id: "settings",
            name: "Settings",
            href: "/admin/plugins/discourse-ai/ai-personas",
          },
        ],
      },
      {
        id: "concepts",
        name: "Concepts",
        icon: "lightbulb",
        description: "Find the themes and ideas people keep talking about.",
        currentHref: "/admin/site_settings/category/all_results?filter=concept",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
          },
        ],
        isNew: true,
      },
      {
        id: "embeddings",
        name: "Embeddings",
        icon: "diagram-project",
        description: "Power related topics and semantic search.",
        currentHref: "/admin/plugins/discourse-ai/ai-embeddings",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
          },
        ],
      },
      {
        id: "image-caption",
        name: "Image caption",
        icon: "image",
        description: "Suggest captions and alt text for uploaded images.",
        currentHref:
          "/admin/site_settings/category/all_results?filter=ai_helper_image_caption",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
          },
        ],
      },
      {
        id: "ai-search",
        name: "AI search",
        icon: "magnifying-glass",
        description: "",
        currentHref: "/admin/plugins/discourse-ai/ai-features",
        shortcut: true,
        canonicalItem: "search",
        canonicalSection: "member-experience",
        canonicalTab: "ai-search",
        canonicalSectionName: "Member experience",
      },
      {
        id: "sentiment-and-emotion",
        name: "Sentiment and emotion",
        icon: "face-grin-beam",
        description: "Classify posts by sentiment and emotion.",
        currentHref:
          "/admin/site_settings/category/all_results?filter=sentiment",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
          },
        ],
      },
      {
        id: "summaries",
        name: "Summaries",
        icon: "list-ul",
        description: "Catch up on long topics and chat channels in seconds.",
        currentHref: "/admin/site_settings/category/all_results?filter=summar",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
          },
        ],
      },
      {
        id: "translation",
        name: "Translation",
        icon: "language",
        description: "",
        currentHref: "/admin/config/localization",
        shortcut: true,
        canonicalItem: "localization",
        canonicalSection: "member-experience",
        canonicalTab: "ai-translation",
        canonicalSectionName: "Member experience",
      },
      {
        id: "posts-triage",
        name: "Posts triage",
        icon: "filter",
        description: "",
        currentHref: "/admin/plugins/discourse-ai/ai-features",
        shortcut: true,
        canonicalItem: "posts-triage",
        canonicalSection: "moderation",
        canonicalSectionName: "Moderation",
      },
      {
        id: "review-queue-suggestions",
        name: "Review queue suggestions",
        icon: "list-check",
        description: "",
        currentHref: "/admin/plugins/discourse-ai/ai-features",
        shortcut: true,
        canonicalItem: "review-queue-suggestions",
        canonicalSection: "moderation",
        canonicalSectionName: "Moderation",
      },
      {
        id: "spam-detection",
        name: "Spam detection",
        icon: "robot",
        description: "",
        currentHref: "/admin/plugins/discourse-ai/ai-spam",
        shortcut: true,
        canonicalItem: "spam",
        canonicalSection: "moderation",
        canonicalTab: "ai-spam-detection",
        canonicalSectionName: "Moderation",
      },
      {
        id: "sentiment-analysis",
        name: "Sentiment analysis",
        icon: "face-smile-beam",
        description: "",
        currentHref: "/admin/dashboard/sentiment",
        shortcut: true,
        canonicalItem: "sentiment-analysis",
        canonicalSection: "analytics",
        canonicalSectionName: "Analytics",
      },
      {
        id: "discord-integration",
        name: "Discord integration",
        icon: "discord",
        description: "",
        currentHref: "/admin/site_settings/category/all_results?filter=discord",
        shortcut: true,
        canonicalItem: "discord-integration",
        canonicalSection: "integrations",
        canonicalSectionName: "Integrations",
      },
    ],
  },
  {
    id: "integrations",
    name: "Integrations",
    icon: "plug",
    description: "Connect Discourse to the products your team already uses.",
    items: [
      {
        id: "chat-integrations",
        name: "Chat integrations",
        icon: "comments",
        description: "Send updates to Slack, Teams, Telegram and more.",
        currentHref: "/admin/plugins/chat-integration",
        tabs: [
          {
            id: "providers",
            name: "Providers",
            hasSettings: true,
          },
          {
            id: "settings",
            name: "Settings",
            href: "/admin/plugins/chat-integration",
          },
        ],
      },
      {
        id: "discord-integration",
        name: "Discord integration",
        icon: "discord",
        description: "Bring your AI agents into your Discord server.",
        currentHref: "/admin/site_settings/category/all_results?filter=discord",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
          },
        ],
        ai: true,
      },
      {
        id: "github",
        name: "GitHub",
        icon: "github",
        description:
          "Link commits, pull requests and issues to your community.",
        currentHref: "/admin/plugins/discourse-github",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
          },
        ],
      },
      {
        id: "patreon",
        name: "Patreon",
        icon: "patreon",
        description: "Sync patrons into groups so supporters get access.",
        currentHref: "/admin/plugins/discourse-patreon",
        tabs: [
          {
            id: "filters",
            name: "Filters",
            hasSettings: true,
          },
          {
            id: "settings",
            name: "Settings",
            href: "/admin/plugins/discourse-patreon",
          },
        ],
      },
      {
        id: "salesforce",
        name: "Salesforce",
        icon: "salesforce",
        description: "Sync people and cases with Salesforce.",
        currentHref:
          "/admin/site_settings/category/all_results?filter=salesforce",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            href: "/admin/site_settings/category/all_results?filter=salesforce",
          },
        ],
      },
      {
        id: "zendesk",
        name: "Zendesk",
        icon: "headset",
        description: "Turn topics into support tickets and keep them in sync.",
        currentHref: "/admin/site_settings/category/all_results?filter=zendesk",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
          },
        ],
      },
      {
        id: "rss-polling",
        name: "RSS polling",
        icon: "rss",
        description: "Turn posts from RSS and Atom feeds into topics.",
        currentHref: "/admin/plugins/rss_polling",
        tabs: [
          {
            id: "feeds",
            name: "Feeds",
            hasSettings: true,
          },
          {
            id: "settings",
            name: "Settings",
            href: "/admin/plugins/rss_polling",
          },
        ],
      },
    ],
  },
  {
    id: "developers",
    name: "Developers",
    icon: "code",
    description:
      "Build on Discourse: API keys, webhooks, the MCP server, embedding, developer tools and rate limits.",
    items: [
      {
        id: "api-keys",
        name: "API keys",
        icon: "key",
        description: "Let your own scripts and services talk to Discourse.",
        currentHref: "/admin/api/keys",
        tabs: [
          {
            id: "api-keys",
            name: "API keys",
            route: "adminApiKeys",
          },
          {
            id: "user-api-keys",
            name: "User API keys",
            hasSettings: true,
          },
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
            covers: ["adminApiKeys.settings"],
          },
        ],
      },
      {
        id: "webhooks",
        name: "Webhooks",
        icon: "arrows-rotate",
        description: "Send events to other services as they happen.",
        currentHref: "/admin/api/web_hooks",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            route: "adminWebHooks",
          },
        ],
      },
      {
        id: "mcp-server",
        name: "MCP server",
        icon: "plug",
        description:
          "Let AI tools like Claude and ChatGPT read and act on your site.",
        currentHref: "/admin/site_settings/category/all_results?filter=mcp",
        tabs: [
          {
            id: "capabilities",
            name: "Capabilities",
            route: "adminConfig.mcp.capabilities",
            covers: ["adminConfig.mcp.index"],
          },
          {
            id: "access",
            name: "Access",
            route: "adminConfig.mcp.access",
          },
          {
            id: "oauth-clients",
            name: "OAuth clients",
            route: "adminConfig.mcp.clients",
          },
          {
            id: "authorizations",
            name: "Authorizations",
            route: "adminConfig.mcp.authorizations",
          },
          {
            id: "activity",
            name: "Activity",
            route: "adminConfig.mcp.activity",
          },
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
            covers: ["adminConfig.mcp.settings"],
          },
        ],
      },
      {
        id: "embed-on-your-site",
        name: "Embed on your site",
        icon: "code",
        description: "Show topics and comments on your blog or website.",
        currentHref: "/admin/customize/embedding",
        tabs: [
          {
            id: "hosts",
            name: "Hosts",
            route: "adminEmbedding.index",
            covers: ["adminEmbedding"],
          },
          {
            id: "posts-and-topics",
            name: "Posts & topics",
            route: "adminEmbedding.postsAndTopics",
          },
          {
            id: "crawlers",
            name: "Crawlers",
            route: "adminEmbedding.crawlers",
          },
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
            covers: ["adminEmbedding.settings"],
          },
        ],
      },
      {
        id: "developer",
        name: "Developer",
        icon: "keyboard",
        description: "Debugging and developer-only settings.",
        currentHref: "/admin/config/developer",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
            covers: ["adminConfig.developer.settings"],
          },
          {
            id: "error-logs",
            name: "Error logs",
            href: "/logs",
          },
          {
            id: "background-jobs",
            name: "Background jobs",
            href: "/sidekiq",
          },
          {
            id: "safe-mode",
            name: "Safe mode",
            href: "/safe-mode",
          },
          {
            id: "styleguide",
            name: "Styleguide",
            hasSettings: true,
            href: "/styleguide",
          },
        ],
      },
      {
        id: "rate-limits",
        name: "Rate limits",
        icon: "rocket",
        description: "How often people and bots can do things.",
        currentHref:
          "/admin/site_settings/category/all_results?filter=rate_limit",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
            covers: ["adminConfig.rate-limits.settings"],
          },
        ],
      },
    ],
  },
  {
    id: "monetization",
    name: "Monetization",
    icon: "coins",
    description:
      "Earn from your community with ads, affiliate links and paid memberships.",
    items: [
      {
        id: "ads",
        name: "Ads",
        icon: "rectangle-ad",
        description:
          "Show ads from Google, Carbon and others between topics and posts.",
        currentHref: "/admin/plugins/adplugin",
        tabs: [
          {
            id: "ad-slots",
            name: "Ad slots",
            hasSettings: true,
          },
          {
            id: "house-ads",
            name: "House ads",
            href: "/admin/plugins/adplugin",
          },
          {
            id: "dfp-gam",
            name: "DFP / GAM",
            href: "/admin/plugins/adplugin",
          },
          {
            id: "settings",
            name: "Settings",
            href: "/admin/plugins/adplugin",
          },
        ],
      },
      {
        id: "affiliate",
        name: "Affiliate",
        icon: "tag",
        description: "Add your affiliate codes to links to stores like Amazon.",
        currentHref: "/admin/plugins/discourse-affiliate",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
          },
        ],
      },
      {
        id: "subscriptions",
        name: "Subscriptions",
        icon: "credit-card",
        description:
          "Sell memberships that add people to groups, powered by Stripe.",
        currentHref: "/admin/plugins/discourse-subscriptions",
        tabs: [
          {
            id: "products",
            name: "Products",
            hasSettings: true,
          },
          {
            id: "coupons",
            name: "Coupons",
            href: "/admin/plugins/discourse-subscriptions",
          },
          {
            id: "subscriptions",
            name: "Subscriptions",
            href: "/admin/plugins/discourse-subscriptions",
          },
          {
            id: "settings",
            name: "Settings",
            href: "/admin/plugins/discourse-subscriptions",
          },
        ],
      },
    ],
  },
  {
    id: "advanced",
    name: "Advanced",
    icon: "screwdriver-wrench",
    description: "Every setting, plugins, backups, logs and site health.",
    items: [
      {
        id: "all-settings",
        name: "All settings",
        icon: "gears",
        description:
          "Every site setting in one searchable list, including the ones that don't have a better home yet.",
        currentHref: "/admin/site_settings",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            route: "adminAllSettings",
            covers: ["adminSiteSettingsCategory", "adminSiteSettings"],
          },
        ],
      },
      {
        id: "plugins",
        name: "Plugins",
        icon: "puzzle-piece",
        description:
          "Everything installed on your site, including what isn't on this page yet.",
        currentHref: "/admin/plugins",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            route: "adminPlugins.index",
          },
        ],
      },
      {
        id: "backups",
        name: "Backups",
        icon: "box-archive",
        description: "Back up and restore your site.",
        currentHref: "/admin/backups",
        tabs: [
          {
            id: "backups",
            name: "Backups",
            route: "admin.backups",
          },
          {
            id: "logs",
            name: "Logs",
            route: "admin.backups.logs",
          },
          {
            id: "settings",
            name: "Settings",
            hasSettings: true,
            covers: ["admin.backups.settings"],
          },
        ],
      },
      {
        id: "email-logs",
        name: "Email logs",
        icon: "square-envelope",
        description: "Every email sent, skipped, bounced or received.",
        currentHref: "/admin/email-logs/sent",
        tabs: [
          {
            id: "sent",
            name: "Sent",
            route: "adminEmailLogs.sent",
            covers: ["adminEmailLogs"],
          },
          {
            id: "skipped",
            name: "Skipped",
            route: "adminEmailLogs.skipped",
          },
          {
            id: "bounced",
            name: "Bounced",
            route: "adminEmailLogs.bounced",
          },
          {
            id: "received",
            name: "Received",
            route: "adminEmailLogs.received",
          },
          {
            id: "rejected",
            name: "Rejected",
            route: "adminEmailLogs.rejected",
          },
        ],
      },
      {
        id: "problem-checks",
        name: "Problem checks",
        icon: "heart-pulse",
        description: "Things on your site that need attention.",
        currentHref: "/admin/dashboard",
        tabs: [
          {
            id: "settings",
            name: "Settings",
            route: "adminProblemChecks",
          },
        ],
      },
    ],
  },
];
