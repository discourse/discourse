// Spike: generated from the admin IA handoff (data/structure.json, artifact 401 v10).
// `href` points at today's closest admin page until the new item pages exist.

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
        href: "/admin/config/about",
        tabs: ["General", "Legal", "Site admin"],
      },
      {
        id: "setup-wizard",
        name: "Setup wizard",
        icon: "wand-magic",
        description:
          "Walk through the basics again, or restyle the site with the design wizard.",
        href: "/wizard",
        tabs: ["Setup wizard", "Design wizard"],
      },
      {
        id: "manage-account",
        name: "Manage account",
        icon: "id-card",
        description: "Your plan, billing and hosting account.",
        href: "/admin/section/account",
      },
      {
        id: "support",
        name: "Support",
        icon: "life-ring",
        description: "Get help from the Discourse team.",
        href: "/admin/section/account",
      },
      {
        id: "updates",
        name: "Updates",
        icon: "arrows-rotate",
        description:
          "What's new in Discourse, what's coming, and when your site gets it.",
        href: "/admin/whats-new",
        tabs: [
          "What's new",
          "Upcoming changes",
          "Experimental",
          "Manage updates",
        ],
      },
      {
        id: "email-settings",
        name: "Email settings",
        icon: "gear",
        description: "Sending, incoming mail and how emails look.",
        href: "/admin/email",
        tabs: [
          "Settings",
          "Server",
          "Incoming",
          "Appearance",
          "Templates",
          "Preview",
          "Advanced test",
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
        href: "/admin/customize/themes",
        tabs: ["Themes", "Components", "Theme site settings"],
      },
      {
        id: "branding",
        name: "Branding",
        icon: "palette",
        description:
          "Logo, fonts and colours, previously three separate links.",
        href: "/admin/config/logo",
        tabs: ["Logo", "Fonts", "Color palettes"],
      },
      {
        id: "interface-and-layout",
        name: "Interface & layout",
        icon: "table-cells",
        description: "Homepage, topic list and post layout options.",
        href: "/admin/config/interface",
      },
      {
        id: "navigation",
        name: "Navigation",
        icon: "diagram-project",
        description: "Sidebar, header and navigation menu defaults.",
        href: "/admin/config/navigation",
      },
      {
        id: "welcome-banner",
        name: "Welcome banner",
        icon: "sign-hanging",
        description: "Greet visitors at the top of the homepage.",
        href: "/admin/config/welcome-banner",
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
        href: "/admin/config/content",
        tabs: [
          {
            name: "Posting",
            state: "core",
            desc: "Posting rules and limits, sharing, and the stats and thresholds that decide what's popular.",
          },
          {
            name: "Categories",
            state: "core",
            desc: "Create, arrange and secure categories.",
          },
          {
            name: "Tags",
            state: "core",
            desc: "Tag topics, set up tag groups and decide who can tag.",
          },
        ],
      },
      {
        id: "chat",
        name: "Chat",
        icon: "comment",
        description:
          "Real-time channels and direct messages that sit right alongside your topics.",
        href: "/admin/plugins/chat",
        tabs: ["Settings", "Incoming webhooks"],
      },
      {
        id: "live",
        name: "Live",
        icon: "video",
        description:
          "Voice and video rooms members can drop into without leaving your site.",
        href: "/admin/site_settings/category/all_results?filter=live",
        tabs: ["Live rooms", "Recordings", "Reports", "Settings"],
        isNew: true,
      },
      {
        id: "events",
        name: "Events",
        icon: "calendar-days",
        description:
          "Add events to topics, collect RSVPs and show everything on a calendar.",
        href: "/admin/plugins/discourse-calendar",
        tabs: ["Settings", "Holidays"],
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
        href: "/admin/plugins/discourse-doc-categories",
      },
      {
        id: "solved",
        name: "Solved",
        icon: "square-check",
        description:
          "Mark the reply that answered a question, so the next person finds it fast.",
        href: "/admin/plugins/discourse-solved",
      },
      {
        id: "topic-voting",
        name: "Topic Voting",
        icon: "check-to-slot",
        description:
          "Let members vote on ideas and feature requests in the categories you choose.",
        href: "/admin/plugins/discourse-topic-voting",
      },
      {
        id: "blog",
        name: "Blog",
        icon: "newspaper",
        description:
          "Publish posts and announcements with discussion built in underneath.",
        href: "/admin/site_settings/category/all_results?filter=blog",
        tabs: ["Blogs", "Themes", "Settings"],
      },
      {
        id: "post-voting",
        name: "Post voting",
        icon: "arrow-up-wide-short",
        description: "Q&A-style topics where the best answers rise to the top.",
        href: "/admin/plugins/discourse-post-voting",
      },
      {
        id: "policies",
        name: "Policies",
        icon: "file-signature",
        description:
          "Ask members to read and accept policies, and see who has.",
        href: "/admin/plugins/discourse-policy",
      },
      {
        id: "tracking-and-seo",
        name: "Tracking & SEO",
        icon: "chart-pie",
        description:
          "Analytics tags, search engine indexing, crawlers, robots.txt and redirects for old URLs.",
        href: "/admin/config/analytics-and-seo",
        tabs: [
          "Analytics",
          "Search engines",
          "Crawlers",
          "Permalinks",
          "Robots.txt",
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
        href: "/admin/site_settings/category/all_results?filter=boards",
        tabs: ["Boards", "Settings"],
        isNew: true,
      },
      {
        id: "assign",
        name: "Assign",
        icon: "user-tag",
        description:
          "Give topics and posts an owner, a person or a group, so nothing slips through.",
        href: "/admin/plugins/discourse-assign",
      },
      {
        id: "workflows",
        name: "Workflows",
        icon: "code-branch",
        description:
          "Automate your community with visual, event-driven workflows.",
        href: "/admin/plugins/discourse-workflows",
        tabs: [
          "Workflows",
          "Executions",
          "Variables",
          "Credentials",
          "Data tables",
          "Templates",
          "Settings",
        ],
        isNew: true,
      },
      {
        id: "automation",
        name: "Automation",
        icon: "bolt",
        description:
          "Ready-made scripts that run on triggers, like auto-tagging or closing old topics.",
        href: "/admin/plugins/automation",
        tabs: ["Automations", "Settings"],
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
        href: "/admin/config/notifications",
      },
      {
        id: "user-defaults",
        name: "User defaults",
        icon: "circle-user",
        description:
          "The preferences new members start with, like notifications and interface options.",
        href: "/admin/config/user-defaults",
      },
      {
        id: "localization",
        name: "Localization",
        icon: "globe",
        description:
          "Default language, translations and every piece of text on your site.",
        href: "/admin/config/localization",
        tabs: [
          "Languages",
          "Site texts",
          {
            name: "AI translation",
            state: "off",
            ai: true,
            desc: "Translate posts so everyone can read them in their own language.",
          },
        ],
      },
      {
        id: "search",
        name: "Search",
        icon: "magnifying-glass",
        description: "How search ranks, tokenizes and shows results.",
        href: "/admin/site_settings/category/all_results?filter=search",
        tabs: [
          "Settings",
          "Synonyms",
          {
            name: "AI search",
            state: "on",
            ai: true,
            desc: "AI-powered search that understands what people mean.",
          },
        ],
      },
      {
        id: "presence",
        name: "Presence",
        icon: "signal",
        description: "Show who's online and who's replying right now.",
        href: "/admin/site_settings/category/all_results?filter=presence",
      },
      {
        id: "follow",
        name: "Follow",
        icon: "user-plus",
        description: "Let members follow each other and see their activity.",
        href: "/admin/plugins/discourse-follow",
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
        href: "/admin/site_settings/category/all_results?filter=composer",
        tabs: [
          {
            name: "Formatting",
            state: "core",
            desc: "Extras for the composer: math, footnotes, spoilers, checklists, details, local dates and more.",
          },
          {
            name: "Polls",
            state: "on",
            desc: "Let members add polls to their posts.",
          },
          {
            name: "Templates",
            state: "on",
            desc: "Reusable replies and topic formats.",
          },
          {
            name: "Form templates",
            state: "off",
            desc: "Structured forms for new topics.",
          },
        ],
      },
      {
        id: "emoji-and-reactions",
        name: "Emoji & reactions",
        icon: "face-grin-hearts",
        description:
          "Emoji, GIFs and reactions: the ways members express themselves.",
        href: "/admin/config/emoji",
        tabs: [
          {
            name: "Emoji",
            state: "on",
            desc: "Emoji sets and custom emoji.",
          },
          {
            name: "GIFs",
            state: "off",
            desc: "Search and insert GIFs from the composer.",
          },
          {
            name: "Reactions",
            state: "on",
            desc: "Let members respond with more than a like.",
          },
        ],
      },
      {
        id: "uploads-and-previews",
        name: "Uploads & previews",
        icon: "file-image",
        description:
          "File uploads and the rich previews shown for pasted links.",
        href: "/admin/config/files",
        tabs: [
          {
            name: "Files",
            state: "core",
            desc: "Uploads, attachments and file types.",
          },
          {
            name: "Onebox",
            state: "core",
            desc: "Rich previews for pasted links.",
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
        href: "/admin/badges",
        tabs: ["Badges", "Groupings", "Settings"],
      },
      {
        id: "gamification",
        name: "Gamification",
        icon: "trophy",
        description:
          "See who is most active and celebrate top contributors on leaderboards.",
        href: "/admin/plugins/discourse-gamification",
        tabs: ["Leaderboards", "Settings"],
      },
      {
        id: "rewind",
        name: "Rewind",
        icon: "clock-rotate-left",
        description:
          "A yearly recap that shows each member their year in your community.",
        href: "/admin/plugins/discourse-rewind",
        isNew: true,
      },
      {
        id: "anniversaries",
        name: "Anniversaries",
        icon: "cake-candles",
        description: "Celebrate members' birthdays and join anniversaries.",
        href: "/admin/site_settings/category/all_results?filter=anniversar",
      },
      {
        id: "discobot",
        name: "Discobot",
        icon: "robot",
        description:
          "A friendly bot that teaches new members how to use the forum.",
        href: "/admin/plugins/discourse-narrative-bot",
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
        href: "/admin/users/list/active",
        tabs: [
          {
            name: "All users",
            state: "core",
            desc: "Browse, search and manage member accounts.",
          },
          {
            name: "User fields",
            state: "core",
            desc: "Extra profile fields members fill in when they sign up or edit their profile.",
          },
          {
            name: "User notes",
            state: "on",
            desc: "Private notes staff can leave on a member's profile.",
          },
          "Settings",
        ],
      },
      {
        id: "groups",
        name: "Groups",
        icon: "user-group",
        description: "Organize members into groups and grant access together.",
        href: "/admin/groups",
        tabs: [
          {
            name: "All groups",
            state: "core",
            desc: "Organize members into groups and grant access together.",
          },
          {
            name: "Group permissions",
            state: "core",
            desc: "See what each group can see, create and reply to across your categories.",
          },
          "Settings",
        ],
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
        href: "/admin/config/login-and-authentication",
        tabs: [
          "Sign-up & login",
          "Discourse ID",
          "Social logins",
          "DiscourseConnect",
        ],
      },
      {
        id: "login-providers",
        name: "Login providers",
        icon: "key",
        description:
          "Third-party identity providers. Each one is a tab with its own on/off switch.",
        href: "/admin/config/login-and-authentication",
        tabs: [
          {
            name: "Apple",
            icon: "apple",
            brand: true,
            state: "off",
            desc: "Sign in with Apple.",
          },
          {
            name: "Amazon",
            icon: "amazon",
            brand: true,
            state: "off",
            desc: "Sign in with an Amazon account.",
          },
          {
            name: "Microsoft",
            icon: "microsoft",
            brand: true,
            state: "on",
            desc: "Sign in with Microsoft and Entra ID accounts.",
          },
          {
            name: "OAuth2",
            state: "on",
            desc: "Connect any OAuth2 identity provider.",
          },
          {
            name: "OpenID Connect",
            icon: "openid",
            brand: true,
            state: "off",
            desc: "Use your own OpenID Connect provider for single sign-on.",
          },
          {
            name: "LTI",
            state: "off",
            desc: "Launch Discourse from your learning platform.",
          },
        ],
      },
      {
        id: "security",
        name: "Security",
        icon: "lock",
        description:
          "Passwords, two-factor, sessions, CORS and other protections.",
        href: "/admin/config/security",
        tabs: [
          "Settings",
          {
            name: "Captcha",
            state: "off",
            desc: "Ask for a captcha at sign-up and login.",
          },
          "Captcha test",
        ],
      },
      {
        id: "logs-and-screening",
        name: "Logs & screening",
        icon: "user-shield",
        description:
          "Staff action logs, and emails, IPs and URLs you've screened out.",
        href: "/admin/logs/staff_action_logs",
        tabs: [
          "Staff actions",
          "Screened emails",
          "Screened IPs",
          "Screened URLs",
          "Search logs",
        ],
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
        href: "/review",
        tabs: ["Queue", "Settings"],
      },
      {
        id: "moderation",
        name: "Moderation",
        icon: "gavel",
        description: "Flags, silencing, suspensions and who can moderate.",
        href: "/admin/config/flags",
        tabs: ["Flags", "Settings"],
      },
      {
        id: "watched-words",
        name: "Watched words",
        icon: "eye",
        description: "Block, censor, flag or replace words automatically.",
        href: "/admin/customize/watched_words",
        tabs: [
          "Block",
          "Censor",
          "Require approval",
          "Flag",
          "Replace",
          "Link",
          "Tag",
          "Silence",
        ],
      },
      {
        id: "trust-levels",
        name: "Trust levels",
        icon: "user-shield",
        description: "Give members more abilities as they take part.",
        href: "/admin/config/trust-levels",
      },
      {
        id: "spam",
        name: "Spam",
        icon: "robot",
        description: "Spam settings and AI spam detection, now in one place.",
        href: "/admin/config/spam",
        tabs: [
          "Settings",
          {
            name: "AI spam detection",
            state: "on",
            ai: true,
            desc: "Catch spam from new members before anyone sees it.",
          },
        ],
      },
      {
        id: "posts-triage",
        name: "Posts triage",
        icon: "filter",
        description: "Let AI tag, categorize or flag new posts.",
        href: "/admin/plugins/discourse-ai/ai-features",
        ai: true,
      },
      {
        id: "review-queue-suggestions",
        name: "Review queue suggestions",
        icon: "list-check",
        description: "AI suggests an action for each item in the review queue.",
        href: "/admin/plugins/discourse-ai/ai-features",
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
        href: "/admin/dashboard/general",
        tabs: ["Highlights", "Traffic", "Engagement", "Search", "System"],
      },
      {
        id: "reports",
        name: "Reports",
        icon: "chart-bar",
        description:
          "Detailed reports on members, content, engagement and moderation.",
        href: "/admin/reports",
        tabs: ["Reports", "Settings"],
      },
      {
        id: "data-explorer",
        name: "Data Explorer",
        icon: "chart-line",
        description: "Run SQL queries and share reports about your community.",
        href: "/admin/plugins/explorer",
        tabs: ["Queries", "Settings"],
      },
      {
        id: "sentiment-analysis",
        name: "Sentiment analysis",
        icon: "face-smile-beam",
        description: "Track the mood of conversations over time.",
        href: "/admin/dashboard/sentiment",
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
        href: "/admin/plugins/discourse-ai/ai-llms",
        tabs: ["Models", "Credentials", "Tools", "Usage", "Logs", "Settings"],
      },
      {
        id: "ai-helper",
        name: "AI Helper",
        icon: "wand-magic-sparkles",
        description:
          "Help members proofread, translate and improve what they write.",
        href: "/admin/plugins/discourse-ai/ai-features",
      },
      {
        id: "automated-reports",
        name: "Automated reports",
        icon: "file-invoice",
        description:
          "Scheduled AI reports on what's happening in your community.",
        href: "/admin/site_settings/category/all_results?filter=ai_report",
      },
      {
        id: "bot",
        name: "Bot",
        icon: "robot",
        description: "AI agents members can chat with in PMs, chat and topics.",
        href: "/admin/plugins/discourse-ai/ai-personas",
        tabs: ["Agents", "Settings"],
      },
      {
        id: "concepts",
        name: "Concepts",
        icon: "lightbulb",
        description: "Find the themes and ideas people keep talking about.",
        href: "/admin/site_settings/category/all_results?filter=concept",
        isNew: true,
      },
      {
        id: "embeddings",
        name: "Embeddings",
        icon: "diagram-project",
        description: "Power related topics and semantic search.",
        href: "/admin/plugins/discourse-ai/ai-embeddings",
      },
      {
        id: "image-caption",
        name: "Image caption",
        icon: "image",
        description: "Suggest captions and alt text for uploaded images.",
        href: "/admin/site_settings/category/all_results?filter=ai_helper_image_caption",
      },
      {
        id: "ai-search",
        name: "AI search",
        icon: "magnifying-glass",
        description: "",
        href: "/admin/plugins/discourse-ai/ai-features",
        shortcut: true,
      },
      {
        id: "sentiment-and-emotion",
        name: "Sentiment and emotion",
        icon: "face-grin-beam",
        description: "Classify posts by sentiment and emotion.",
        href: "/admin/site_settings/category/all_results?filter=sentiment",
      },
      {
        id: "summaries",
        name: "Summaries",
        icon: "list-ul",
        description: "Catch up on long topics and chat channels in seconds.",
        href: "/admin/site_settings/category/all_results?filter=summar",
      },
      {
        id: "translation",
        name: "Translation",
        icon: "language",
        description: "",
        href: "/admin/config/localization",
        shortcut: true,
      },
      {
        id: "posts-triage",
        name: "Posts triage",
        icon: "filter",
        description: "",
        href: "/admin/plugins/discourse-ai/ai-features",
        shortcut: true,
      },
      {
        id: "review-queue-suggestions",
        name: "Review queue suggestions",
        icon: "list-check",
        description: "",
        href: "/admin/plugins/discourse-ai/ai-features",
        shortcut: true,
      },
      {
        id: "spam-detection",
        name: "Spam detection",
        icon: "robot",
        description: "",
        href: "/admin/plugins/discourse-ai/ai-spam",
        shortcut: true,
      },
      {
        id: "sentiment-analysis",
        name: "Sentiment analysis",
        icon: "face-smile-beam",
        description: "",
        href: "/admin/dashboard/sentiment",
        shortcut: true,
      },
      {
        id: "discord-integration",
        name: "Discord integration",
        icon: "discord",
        description: "",
        href: "/admin/site_settings/category/all_results?filter=discord",
        shortcut: true,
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
        href: "/admin/plugins/chat-integration",
        tabs: ["Providers", "Settings"],
      },
      {
        id: "discord-integration",
        name: "Discord integration",
        icon: "discord",
        description: "Bring your AI agents into your Discord server.",
        href: "/admin/site_settings/category/all_results?filter=discord",
        ai: true,
      },
      {
        id: "github",
        name: "GitHub",
        icon: "github",
        description:
          "Link commits, pull requests and issues to your community.",
        href: "/admin/plugins/discourse-github",
      },
      {
        id: "patreon",
        name: "Patreon",
        icon: "patreon",
        description: "Sync patrons into groups so supporters get access.",
        href: "/admin/plugins/discourse-patreon",
        tabs: ["Filters", "Settings"],
      },
      {
        id: "salesforce",
        name: "Salesforce",
        icon: "salesforce",
        description: "Sync people and cases with Salesforce.",
        href: "/admin/site_settings/category/all_results?filter=salesforce",
      },
      {
        id: "zendesk",
        name: "Zendesk",
        icon: "headset",
        description: "Turn topics into support tickets and keep them in sync.",
        href: "/admin/site_settings/category/all_results?filter=zendesk",
      },
      {
        id: "rss-polling",
        name: "RSS polling",
        icon: "rss",
        description: "Turn posts from RSS and Atom feeds into topics.",
        href: "/admin/plugins/rss_polling",
        tabs: ["Feeds", "Settings"],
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
        href: "/admin/api/keys",
        tabs: ["API keys", "User API keys", "Settings"],
      },
      {
        id: "webhooks",
        name: "Webhooks",
        icon: "arrows-rotate",
        description: "Send events to other services as they happen.",
        href: "/admin/api/web_hooks",
      },
      {
        id: "mcp-server",
        name: "MCP server",
        icon: "plug",
        description:
          "Let AI tools like Claude and ChatGPT read and act on your site.",
        href: "/admin/site_settings/category/all_results?filter=mcp",
        tabs: [
          "Capabilities",
          "Access",
          "OAuth clients",
          "Authorizations",
          "Activity",
          "Settings",
        ],
      },
      {
        id: "embed-on-your-site",
        name: "Embed on your site",
        icon: "code",
        description: "Show topics and comments on your blog or website.",
        href: "/admin/customize/embedding",
        tabs: ["Hosts", "Posts & topics", "Crawlers", "Settings"],
      },
      {
        id: "developer",
        name: "Developer",
        icon: "keyboard",
        description: "Debugging and developer-only settings.",
        href: "/admin/config/developer",
        tabs: [
          "Settings",
          "Error logs",
          "Background jobs",
          "Safe mode",
          "Styleguide",
        ],
      },
      {
        id: "rate-limits",
        name: "Rate limits",
        icon: "rocket",
        description: "How often people and bots can do things.",
        href: "/admin/site_settings/category/all_results?filter=rate_limit",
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
        href: "/admin/plugins/adplugin",
        tabs: ["Ad slots", "House ads", "DFP / GAM", "Settings"],
      },
      {
        id: "affiliate",
        name: "Affiliate",
        icon: "tag",
        description: "Add your affiliate codes to links to stores like Amazon.",
        href: "/admin/plugins/discourse-affiliate",
      },
      {
        id: "subscriptions",
        name: "Subscriptions",
        icon: "credit-card",
        description:
          "Sell memberships that add people to groups, powered by Stripe.",
        href: "/admin/plugins/discourse-subscriptions",
        tabs: ["Products", "Coupons", "Subscriptions", "Settings"],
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
        href: "/admin/site_settings",
      },
      {
        id: "plugins",
        name: "Plugins",
        icon: "puzzle-piece",
        description:
          "Everything installed on your site, including what isn't on this page yet.",
        href: "/admin/plugins",
      },
      {
        id: "backups",
        name: "Backups",
        icon: "box-archive",
        description: "Back up and restore your site.",
        href: "/admin/backups",
        tabs: ["Backups", "Logs", "Settings"],
      },
      {
        id: "email-logs",
        name: "Email logs",
        icon: "square-envelope",
        description: "Every email sent, skipped, bounced or received.",
        href: "/admin/email-logs/sent",
        tabs: ["Sent", "Skipped", "Bounced", "Received", "Rejected"],
      },
      {
        id: "problem-checks",
        name: "Problem checks",
        icon: "heart-pulse",
        description: "Things on your site that need attention.",
        href: "/admin/dashboard",
      },
    ],
  },
];

export function findAdminIaSection(id) {
  return ADMIN_IA_SECTIONS.find((section) => section.id === id);
}
