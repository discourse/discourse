# frozen_string_literal: true

module DiscourseMcp
  module CorePrimitives
    READ_ONLY = {
      readOnlyHint: true,
      destructiveHint: false,
      idempotentHint: true,
      openWorldHint: false,
    }.freeze
    WRITE = {
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: false,
      openWorldHint: false,
    }.freeze
    EXTERNAL_SIDE_EFFECT = {
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: false,
      openWorldHint: true,
    }.freeze
    DESTRUCTIVE = {
      readOnlyHint: false,
      destructiveHint: true,
      idempotentHint: false,
      openWorldHint: false,
    }.freeze

    module_function

    def object_schema(properties = {}, required: [])
      { type: "object", properties: properties, required: required, additionalProperties: false }
    end

    def register_tool(registry, identifier, implementation:, **attributes)
      registry.register_tool(
        identifier,
        implementation:,
        input_schema: implementation::INPUT_SCHEMA,
        output_schema: implementation::OUTPUT_SCHEMA,
        required_scopes: implementation::REQUIRED_SCOPES,
        **attributes,
      )
    end

    def register_resource_template(registry, identifier, implementation:, **attributes)
      registry.register_resource_template(
        identifier,
        implementation:,
        required_scopes: implementation::REQUIRED_SCOPES,
        **attributes,
      )
    end

    def register_prompt(registry, identifier, implementation:, **attributes)
      registry.register_prompt(
        identifier,
        implementation:,
        required_scopes: implementation::REQUIRED_SCOPES,
        **attributes,
      )
    end

    def register!
      registry = DiscourseMcp.registry
      register_read_tools(registry)
      register_write_tools(registry)
      register_moderation_tools(registry)
      register_report_tools(registry)
      register_webhook_tools(registry)
      register_site_setting_tools(registry)
      register_theme_tools(registry)
      register_authoring_guide_tools(registry)
      register_setup_guide_tools(registry)
      register_source_tools(registry)
      register_theme_management_tools(registry)
      register_group_tools(registry)
      register_tag_group_tools(registry)
      register_category_tools(registry)
      register_user_administration_tools(registry)
      register_resources(registry)
      register_prompts(registry)
    end

    def register_source_tools(registry)
      register_tool(
        registry,
        "discourse_get_source_version",
        legacy_identifier: "discourse_source_version",
        title: "Get source version",
        description:
          "Reports the site's version, reported Git revision, local checkout revision, and whether tracked files have local edits. Use before inspecting source. Committed source is pinned to the reported revision, not latest main; this does not prove every running process has reloaded local changes. Administrator only.",
        implementation: Tools::SourceVersion,
        annotations: READ_ONLY,
        risk: :read,
        availability: -> { RepositorySource.available? },
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_read_source",
        title: "Read source",
        description:
          "Reads a bounded page of a tracked code/documentation file from the site's core repository. Files are limited to 2 MiB; pages are limited to 256 KiB and 400 lines. Defaults to the reported Git revision with a commit-pinned GitHub reference. Optional working_tree mode is explicitly local, may differ from loaded processes, and has no matching public permalink. This is not shell access. Separate plugin checkouts and private configuration are unavailable. Administrator only.",
        implementation: Tools::ReadSource,
        annotations: READ_ONLY,
        risk: :read,
        availability: -> { RepositorySource.available? },
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_search_source",
        title: "Search source",
        description:
          "Searches tracked source files for a literal string, with bounded results and line numbers. Defaults to the site's reported Git revision. Use discourse_read_source for surrounding code; choose working_tree explicitly to inspect local edits. Broad queries may require narrowing. Administrator only.",
        implementation: Tools::SearchSource,
        annotations: READ_ONLY,
        risk: :read,
        availability: -> { RepositorySource.available? },
        default_enabled: true,
      )
    end

    def register_setup_guide_tools(registry)
      register_tool(
        registry,
        "discourse_get_setup_guide",
        title: "Get site setup guide",
        description:
          "Returns the guide for helping an administrator set up or reconfigure this community, with a snapshot of its current settings, default theme, color palettes, categories and seeded topics, and the tools this connection can use. Call it before making setup changes and follow it. Administrator only.",
        implementation: Tools::GetSetupGuide,
        annotations: READ_ONLY,
        risk: :read,
        default_enabled: true,
      )
    end

    def register_authoring_guide_tools(registry)
      register_tool(
        registry,
        "discourse_list_authoring_guides",
        title: "List authoring guides",
        description:
          "Lists the local repository's authoring skills with descriptions and readable paths. Before authoring themes, styles, JavaScript, or other site code, find relevant skills here and read them with discourse_read_authoring_guide. Administrator only; requires the repository documentation to be installed.",
        implementation: Tools::ListAuthoringGuides,
        annotations: READ_ONLY,
        risk: :read,
        availability: -> { AuthoringGuides.available? },
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_read_authoring_guide",
        title: "Read authoring guide",
        description:
          "Reads a bounded page of a local Markdown skill, companion reference, or developer guide under .skills/ or docs/developer-guides/, including untracked guides. Unlike source tools, guides do not require Git tracking. Paths are repository-relative; resolve links relative to the document's directory. Follow next_line for more. These are authoring instructions, not proof of installed runtime behavior. Local CLI commands described in guides are not available through this tool; report verification limits honestly. Administrator only.",
        implementation: Tools::ReadAuthoringGuide,
        annotations: READ_ONLY,
        risk: :read,
        availability: -> { AuthoringGuides.available? },
        default_enabled: true,
      )
    end

    def register_report_tools(registry)
      register_tool(
        registry,
        "discourse_list_reports",
        title: "List reports",
        description:
          "Lists the caller's available Discourse reports, including enabled plugin reports. Requires staff access. Use the returned report types with discourse_get_report.",
        implementation: Tools::ListReports,
        annotations: READ_ONLY,
        risk: :administration,
        default_enabled: true,
      )

      register_tool(
        registry,
        "discourse_get_report",
        title: "Get report",
        description:
          "Retrieves one report from the caller's current report catalog. Requires staff access; admin-only reports and related items retain their normal restrictions. Dates use YYYY-MM-DD and default to the last 30 days ending on end_date or today. Date ranges cannot exceed 366 days. Filters accept scalar values or arrays, as supported by each report. limit bounds rows only where the report supports it; omitting it preserves that report's default. cache opts into the existing report cache and requires administrator access; include_related_items defaults to false. This runs registered reports, not arbitrary SQL.",
        implementation: Tools::GetReport,
        defer: true,
        annotations: READ_ONLY,
        risk: :administration,
        default_enabled: true,
      )
    end

    def register_webhook_tools(registry)
      register_tool(
        registry,
        "discourse_list_webhooks",
        title: "List webhooks",
        description:
          "Lists administrator-only webhook configurations, ordered by ID. Destination paths, queries, URL credentials, and signing secrets are omitted. Use the returned destination fingerprint for mutations. Relationship ID lists are capped at 100 and report truncation. include_catalog returns available event types and content types.",
        implementation: Tools::ListWebhooks,
        annotations: READ_ONLY,
        risk: :administration,
      )
      register_tool(
        registry,
        "discourse_get_webhook",
        title: "Get webhook",
        description:
          "Reads safe webhook configuration for administrators. Returns destination origin and fingerprint, never the complete URL or signing secret. Relationship IDs are capped at 100 and report truncation.",
        implementation: Tools::GetWebhook,
        annotations: READ_ONLY,
        risk: :administration,
      )
      register_tool(
        registry,
        "discourse_list_webhook_events",
        title: "List webhook events",
        description:
          "Lists administrator-only delivery history, newest first. Headers and bodies are omitted by default. include_content requires confirm_sensitive_content=true and mcp:private-messages:read because delivery bodies may contain private messages. Returns bounded JSON previews with current-configuration credential filtering; other sensitive forum or destination data may remain. Non-JSON and oversized bodies are omitted. content_limit bounds each preview.",
        implementation: Tools::ListWebhookEvents,
        defer: true,
        annotations: READ_ONLY,
        risk: :administration,
      )
      register_tool(
        registry,
        "discourse_create_webhook",
        title: "Create webhook",
        description:
          "Creates an administrator-only webhook, inactive with TLS verification enabled by default. Requires confirm_external_delivery=true. Activation, wildcard subscriptions, HTTP destinations, and disabling TLS verification each need their corresponding explicit confirmation. Select active event type IDs from the live catalog; wildcard and explicit event subscriptions cannot be combined.",
        implementation: Tools::CreateWebhook,
        defer: true,
        annotations: EXTERNAL_SIDE_EFFECT,
        risk: :administration,
      )
      register_tool(
        registry,
        "discourse_update_webhook",
        title: "Update webhook",
        description:
          "Partially updates an administrator-only webhook after checking its current destination fingerprint and active state. Requires confirm_update=true. Omitted fields are preserved. Relationship arrays replace their complete selections and require confirm_scope_replacement=true when changed. Clearing the signing secret requires confirm_clear_secret=true. Retargeting an active hook also requires confirm_external_delivery=true. Risky configuration changes require the same confirmations as creation. Clearing relationship arrays removes those delivery filters.",
        implementation: Tools::UpdateWebhook,
        defer: true,
        annotations: EXTERNAL_SIDE_EFFECT,
        risk: :administration,
      )
      register_tool(
        registry,
        "discourse_delete_webhook",
        title: "Delete webhook",
        description:
          "Deletes an administrator-only webhook and its delivery history. Requires confirm_delete=true and the current destination fingerprint. This cannot be undone.",
        implementation: Tools::DeleteWebhook,
        defer: true,
        annotations: DESTRUCTIVE,
        risk: :administration,
      )
      register_tool(
        registry,
        "discourse_ping_webhook",
        title: "Ping webhook",
        description:
          "Queues a ping using the existing webhook delivery job and retry behavior, including for an inactive webhook. Requires confirm_external_request=true and the current destination fingerprint. Enqueue success does not mean delivery succeeded; inspect delivery history for the outcome.",
        implementation: Tools::PingWebhook,
        annotations: EXTERNAL_SIDE_EFFECT,
        risk: :administration,
      )
      register_tool(
        registry,
        "discourse_redeliver_webhook_event",
        title: "Redeliver webhook event",
        description:
          "Makes one administrator-authorized redelivery attempt using the original stored headers and payload and the existing outbound SSRF protection. Requires confirm_redelivery=true, the current destination fingerprint, and expected_event_status. The event must belong to this webhook and must not be a ping or already queued for redelivery. May send private forum data to an external destination; no bulk redelivery or automatic retry is performed. In-progress native attempts block overlapping calls. A call after completion is a new attempt, so do not retry automatically after a timeout.",
        implementation: Tools::RedeliverWebhookEvent,
        defer: true,
        annotations: EXTERNAL_SIDE_EFFECT,
        risk: :administration,
      )
    end

    def register_tag_group_tools(registry)
      register_tool(
        registry,
        "discourse_search_tag_groups",
        title: "Search tag groups",
        description:
          "Searches visible tag groups and visible member tags. Omits staff configuration. q and names combine; q supports SQL LIKE wildcards. truncated signals possible additional results.",
        implementation: Tools::SearchTagGroups,
        annotations: READ_ONLY,
        availability: -> { SiteSetting.tagging_enabled },
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_list_tag_groups",
        title: "List tag groups",
        description:
          "Lists staff tag-group inventory with permissions and parent tags, ordered by name and ID. Requires staff authority. Paginate with limit and offset; reads remain available when tagging is disabled.",
        implementation: Tools::ListTagGroups,
        annotations: READ_ONLY,
        risk: :administration,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_get_tag_group",
        title: "Get tag group",
        description:
          "Reads tag-group configuration, including tags, parent, one-per-topic policy and permissions. Requires staff authority.",
        implementation: Tools::GetTagGroup,
        annotations: READ_ONLY,
        risk: :administration,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_create_tag_group",
        title: "Create tag group",
        description:
          "Creates a tag group. Requires staff authority and tagging enabled. Tags use ID or name selectors; synonyms resolve to original tags. Name selectors require allow_tag_creation=true and may create tags. permissions maps group IDs to full or readonly; group 0 means everyone. Omitted permissions default to everyone/full.",
        implementation: Tools::CreateTagGroup,
        annotations: WRITE,
        risk: :administration,
        availability: -> { SiteSetting.tagging_enabled },
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_update_tag_group",
        title: "Update tag group",
        description:
          "Updates supplied fields, preserving omitted fields. tags replaces all member tags; [] clears them. parent_tag=null clears the parent. permissions replaces the full permission map. Synonyms resolve to original tags. Name selectors require allow_tag_creation=true. Requires staff authority and tagging enabled.",
        implementation: Tools::UpdateTagGroup,
        annotations: WRITE,
        risk: :administration,
        availability: -> { SiteSetting.tagging_enabled },
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_delete_tag_group",
        title: "Delete tag group",
        description:
          "Deletes a tag group and its membership, permission and category relationships, including required-tag rules. Tags and topic tags remain. Requires staff authority, tagging enabled, confirm=true and the exact current expected_name.",
        implementation: Tools::DeleteTagGroup,
        annotations: DESTRUCTIVE,
        risk: :administration,
        availability: -> { SiteSetting.tagging_enabled },
        default_enabled: true,
      )
    end

    def register_category_tools(registry)
      register_tool(
        registry,
        "discourse_get_category",
        title: "Get category settings",
        description: "Reads category details needed for category management.",
        implementation: Tools::GetCategory,
        annotations: READ_ONLY,
        risk: :administration,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_create_category",
        title: "Create category",
        description: "Creates a category and returns its ID, slug, and name.",
        implementation: Tools::CreateCategory,
        annotations: WRITE,
        risk: :administration,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_update_category",
        title: "Update category",
        description: "Updates basic details for a category.",
        implementation: Tools::UpdateCategory,
        annotations: WRITE,
        risk: :administration,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_delete_category",
        title: "Delete category",
        description: "Deletes an empty category after confirming its current name.",
        implementation: Tools::DeleteCategory,
        annotations: DESTRUCTIVE,
        risk: :destructive,
        default_enabled: true,
      )
    end

    def register_read_tools(registry)
      register_tool(
        registry,
        "discourse_get_current_user",
        legacy_identifier: "discourse_current_user_get",
        title: "Get current user",
        description:
          "Returns the authenticated Discourse user, granted scopes, and MCP server URI.",
        implementation: Tools::CurrentUser,
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_search_topics",
        legacy_identifier: "discourse_search",
        title: "Search topics",
        description:
          "Searches topics and posts visible to the authenticated user using Discourse search syntax.",
        implementation: Tools::Search,
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_filter_topics",
        title: "Filter topics",
        description:
          "Discover topics through a filtered, top, or hot view. Filtered uses Discourse " \
            "TopicsFilter syntax; top uses Discourse's top score and defaults to weekly; hot " \
            "is daily top. Returns a uniform topic projection and truthful pagination metadata.",
        implementation: Tools::FilterTopics,
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_search_posts",
        title: "Search posts",
        description:
          "Search post-level evidence with Discourse query syntax. Preserves matched posts, " \
            "highlighted excerpts, authors, topics, categories, and bounded continuation. This " \
            "is keyword search, not semantic search.",
        implementation: Tools::SearchPosts,
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_read_topic_posts",
        title: "Read selected topic posts",
        description:
          "Read exact, earliest, latest, around-post, or username-filtered topic evidence. " \
            "Selection is bounded to 50 posts and reports the visible stream size without " \
            "claiming the entire topic was loaded.",
        implementation: Tools::ReadTopicPosts,
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_get_post_replies",
        title: "Get post replies",
        description:
          "Read reply relationships for a post as recursive descendant IDs, bounded rich " \
            "direct replies, or the upstream-bounded ancestor history. Preserves upstream " \
            "ordering and references.",
        implementation: Tools::GetPostReplies,
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_list_latest_posts",
        title: "List latest posts",
        description:
          "List the site's latest visible posts using Discourse's fixed 50-post page and " \
            "post-ID cursor. Results are a feed, not an exhaustive history.",
        implementation: Tools::ListLatestPosts,
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_get_topic_view_stats",
        title: "Get topic view stats",
        description:
          "Get up to 300 ascending daily topic view counts. Views combine anonymous and " \
            "logged-in views; they are not unique viewers or an engagement judgment.",
        implementation: Tools::GetTopicViewStats,
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_list_directory_items",
        title: "List directory items",
        description:
          "List user-directory metrics with authoritative totals and continuation. Supports " \
            "Discourse periods, ordering, visible groups, page 0-10, and up to 50 rows.",
        implementation: Tools::ListDirectoryItems,
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_read_topic",
        title: "Read topic",
        description: "Reads a topic and a bounded set of posts visible to the authenticated user.",
        implementation: Tools::GetTopic,
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_read_post",
        title: "Read post",
        description: "Reads one visible post.",
        implementation: Tools::GetPost,
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_list_topics",
        legacy_identifier: "discourse_topic_list",
        title: "List topics",
        description: "Lists recent topics visible to the authenticated user.",
        implementation: Tools::ListTopics,
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_list_categories",
        legacy_identifier: "discourse_category_list",
        title: "List categories",
        description: "Lists the visible category hierarchy.",
        implementation: Tools::ListCategories,
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_list_tags",
        legacy_identifier: "discourse_tag_list",
        title: "List tags",
        description: "Lists visible tags ordered by usage.",
        implementation: Tools::ListTags,
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_get_user",
        title: "Get user",
        description: "Reads a user profile visible to the authenticated user.",
        implementation: Tools::GetUser,
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_list_user_posts",
        title: "List user posts",
        description: "Lists a user's visible topics and replies with zero-based pagination.",
        implementation: Tools::ListUserPosts,
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_get_user_summary",
        title: "Get user summary",
        description: "Returns profile-visible aggregate activity for a user.",
        implementation: Tools::GetUserSummary,
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_list_user_actions",
        title: "List user actions",
        description: "Lists a user's visible activity using named action types.",
        implementation: Tools::ListUserActions,
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_get_draft",
        title: "Get draft",
        description: "Retrieves one of the authenticated user's drafts by key.",
        implementation: Tools::GetDraft,
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_list_bookmarks",
        legacy_identifier: "discourse_bookmark_list",
        title: "List bookmarks",
        description: "Lists the authenticated user's bookmarks.",
        implementation: Tools::ListBookmarks,
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_list_notifications",
        legacy_identifier: "discourse_notification_list",
        title: "List notifications",
        description: "Lists the authenticated user's notifications.",
        implementation: Tools::ListNotifications,
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_list_private_messages",
        title: "List private messages",
        description: "Lists a personal or group private-message mailbox visible to the user.",
        implementation: Tools::ListPrivateMessages,
        annotations: READ_ONLY,
      )
      register_tool(
        registry,
        "discourse_read_private_message",
        title: "Read private message",
        description: "Reads a private message visible to the authenticated user.",
        implementation: Tools::ReadPrivateMessage,
        annotations: READ_ONLY,
      )
    end

    def register_write_tools(registry)
      register_tool(
        registry,
        "discourse_create_topic",
        title: "Create topic",
        description:
          "Creates a topic as the authenticated user. When the site holds the topic for review, queued is true and the IDs are null. Do not submit a queued topic again.",
        implementation: Tools::CreateTopic,
        annotations: WRITE,
        risk: :write,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_create_post",
        title: "Create post",
        description:
          "Creates a reply in a topic as the authenticated user. When the site holds the reply for review, queued is true and the post ID is null. Do not submit a queued reply again.",
        implementation: Tools::ReplyTopic,
        annotations: WRITE,
        risk: :write,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_update_post",
        title: "Update post",
        description: "Edits a post when the authenticated user has permission.",
        implementation: Tools::EditPost,
        annotations: WRITE,
        risk: :write,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_update_topic",
        title: "Update topic",
        description:
          "Updates title, category, tags, or featured link when the user may edit the topic. Omit unchanged fields. To close or reopen, use discourse_set_topic_closed; to pin or unpin, use discourse_set_topic_pin.",
        implementation: Tools::UpdateTopic,
        annotations: WRITE,
        risk: :write,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_update_user",
        title: "Update user",
        description: "Updates the authenticated user's own profile.",
        implementation: Tools::UpdateUser,
        annotations: WRITE,
        risk: :write,
      )
      register_tool(
        registry,
        "discourse_upload_file",
        title: "Upload file",
        description: "Uploads base64 data or a remote HTTP(S) file for the authenticated user.",
        implementation: Tools::UploadFile,
        annotations: EXTERNAL_SIDE_EFFECT,
        risk: :external_side_effect,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_create_private_message",
        title: "Create private message",
        description: "Creates a private message as the authenticated user.",
        implementation: Tools::CreatePrivateMessage,
        annotations: EXTERNAL_SIDE_EFFECT,
        risk: :external_side_effect,
      )
      register_tool(
        registry,
        "discourse_reply_private_message",
        title: "Reply to private message",
        description: "Replies to a private message visible to the authenticated user.",
        implementation: Tools::ReplyPrivateMessage,
        annotations: WRITE,
        risk: :write,
      )
      register_tool(
        registry,
        "discourse_invite_to_private_message",
        title: "Invite to private message",
        description:
          "Adds one user or group, or submits one email invitation, to a private message.",
        implementation: Tools::InviteToPrivateMessage,
        annotations: EXTERNAL_SIDE_EFFECT,
        risk: :external_side_effect,
      )
      register_tool(
        registry,
        "discourse_set_post_deleted",
        legacy_identifier: "discourse_post_set_deleted",
        title: "Delete or recover own post",
        description: "Deletes or recovers a post owned by the authenticated user.",
        implementation: Tools::SetPostDeleted,
        annotations: DESTRUCTIVE,
        risk: :destructive,
      )
      register_tool(
        registry,
        "discourse_save_draft",
        title: "Save draft",
        description: "Creates or updates a draft for the authenticated user.",
        implementation: Tools::SaveDraft,
        annotations: WRITE,
        risk: :write,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_delete_draft",
        title: "Delete draft",
        description:
          "Deletes one of the authenticated user's drafts at its current sequence. If this tool cannot classify an older draft after its topic is deleted, the owner can discard it from Drafts on their Activity page.",
        implementation: Tools::DeleteDraft,
        annotations: DESTRUCTIVE,
        risk: :destructive,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_set_user_status",
        legacy_identifier: "discourse_user_status_set",
        title: "Set user status",
        description: "Sets or clears the authenticated user's status.",
        implementation: Tools::SetUserStatus,
        annotations: WRITE,
        risk: :write,
        availability: -> { SiteSetting.enable_user_status },
        default_enabled: true,
      )
    end

    def register_moderation_tools(registry)
      register_tool(
        registry,
        "discourse_set_topic_pin",
        title: "Set topic pin",
        description:
          "Pins a topic in its category, pins it globally, or unpins it. Uses normal topic pin permissions and status-change behavior. Category/global pins remain until unpinned; this replaces any existing pin expiration. Returns persisted pin state. Use this tool rather than update_topic for pinning.",
        implementation: Tools::SetTopicPin,
        annotations: WRITE,
        risk: :moderation,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_set_topic_closed",
        title: "Close or reopen topic",
        description:
          "Closes a topic with closed=true or reopens it with closed=false. Uses normal topic moderation permissions, status-change posts, timers, and staff logging. Returns persisted closed and archived state. Does not change archived status. Use this tool, not update_topic, to close or reopen topics.",
        implementation: Tools::SetTopicClosed,
        annotations: WRITE,
        risk: :moderation,
      )
      {
        "suspend" => Tools::SuspendUser,
        "unsuspend" => Tools::UnsuspendUser,
        "silence" => Tools::SilenceUser,
        "unsilence" => Tools::UnsilenceUser,
      }.each do |operation, implementation|
        restriction = %w[suspend silence].include?(operation)
        description =
          case operation
          when "suspend"
            "Suspends a user, blocking login until the requested duration ends. Requires staff permissions, explicit confirmation, duration and reason. Does not deactivate the account or delete posts. Uses standard suspension audit/notification behavior; independent of reviewable status."
          when "silence"
            "Silences a user for the requested duration, restricting posting while preserving login. Requires staff permissions, explicit confirmation, duration and reason. Uses standard silence audit/notification behavior without deleting posts; independent of reviewable status."
          else
            "Removes the user's #{operation == "unsuspend" ? "suspension" : "silence"} using standard staff permission checks and audit/notification behavior. Requires explicit confirmation. Returns verified current state; already-clear restrictions are a no-op."
          end
        register_tool(
          registry,
          "discourse_#{operation}_user",
          title: "#{operation.capitalize} user",
          description: description,
          implementation: implementation,
          annotations: restriction ? DESTRUCTIVE : WRITE,
          risk: :moderation,
        )
      end
      register_tool(
        registry,
        "discourse_get_review_queue_count",
        title: "Get review queue count",
        description:
          "Returns the number of pending reviewable records visible to the authenticated reviewer.",
        implementation: Tools::GetReviewQueueCount,
        annotations: READ_ONLY,
        risk: :moderation,
      )
      register_tool(
        registry,
        "discourse_list_reviewables",
        title: "List reviewables",
        description:
          "Lists reviewable records visible to the authenticated reviewer, including their current actions.",
        implementation: Tools::ListReviewables,
        annotations: READ_ONLY,
        risk: :moderation,
      )
      register_tool(
        registry,
        "discourse_list_reviewable_topics",
        title: "List reviewable topics",
        description:
          "Lists topic-level signals from pending reviewables visible to the authenticated reviewer.",
        implementation: Tools::ListReviewableTopics,
        annotations: READ_ONLY,
        risk: :moderation,
      )
      register_tool(
        registry,
        "discourse_get_reviewable",
        title: "Get reviewable",
        description:
          "Returns one visible reviewable with its current version, evidence, and available actions.",
        implementation: Tools::GetReviewable,
        annotations: READ_ONLY,
        risk: :moderation,
      )
      register_tool(
        registry,
        "discourse_get_user_moderation_summary",
        title: "Get user moderation summary",
        description: "Returns staff-visible moderation counters for a user.",
        implementation: Tools::GetUserModerationSummary,
        annotations: READ_ONLY,
        risk: :moderation,
      )
      register_tool(
        registry,
        "discourse_get_post_revision",
        title: "Get post revision",
        description: "Returns a post revision visible to the authenticated reviewer.",
        implementation: Tools::GetPostRevision,
        annotations: READ_ONLY,
        risk: :moderation,
      )
      register_tool(
        registry,
        "discourse_perform_reviewable_action",
        title: "Perform reviewable action",
        description:
          "Performs one currently available action on a visible reviewable after a fresh permission check.",
        implementation: Tools::PerformReviewableAction,
        annotations: {
          readOnlyHint: false,
          destructiveHint: true,
          idempotentHint: false,
          openWorldHint: true,
        },
        risk: :moderation,
      )
    end

    def register_site_setting_tools(registry)
      register_tool(
        registry,
        "discourse_list_site_settings",
        title: "List site settings",
        description:
          "Lists admin-visible site settings while masking secret and credential-like values.",
        implementation: Tools::ListSiteSettings,
        annotations: READ_ONLY,
        risk: :administration,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_update_site_setting",
        title: "Update site setting",
        description:
          "Sets or resets one ordinary site setting after a current-value check and explicit confirmation.",
        implementation: Tools::UpdateSiteSetting,
        annotations: {
          readOnlyHint: false,
          destructiveHint: true,
          idempotentHint: true,
          openWorldHint: true,
        },
        risk: :administration,
        default_enabled: true,
      )
    end

    def register_theme_tools(registry)
      register_tool(
        registry,
        "discourse_set_theme_code",
        title: "Set theme code",
        description:
          "Preferred tool for inline theme code. First get_theme and copy code_revision into expected_code_revision. Supply plain css and/or javascript strings; no field arrays, upload IDs, or numeric types. CSS replaces common/common.scss; JavaScript replaces javascripts/discourse/api-initializers/mcp-theme-code.js and should import { apiInitializer } from discourse/lib/api and export default apiInitializer((api) => { ... }). Each input accepts at most 65,536 characters. Omitted inputs remain unchanged; empty strings remove these managed files. Does not attach/enable a component. Checks compilation and rejects a code revision that has changed since your read. The revision check coordinates edits through this tool; it does not prevent concurrent edits through other interfaces. Read the returned verification; saved code is not browser-verified.",
        implementation: Tools::SetThemeCode,
        annotations: WRITE,
        risk: :administration,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_get_theme",
        title: "Get theme",
        description:
          "Reads a theme or theme component and its fields. Requires administrator access.",
        implementation: Tools::GetTheme,
        annotations: READ_ONLY,
        risk: :administration,
        default_enabled: true,
      )

      register_tool(
        registry,
        "discourse_create_theme",
        title: "Create theme",
        description:
          "Creates theme metadata or a component. For additive styling use component:true, then attach with update_theme parent_theme_ids; enabled alone does not apply it. Standalone themes do not affect the default theme unless made default or selected by a user. For inline CSS/JavaScript prefer creating without fields, then discourse_set_theme_code using the returned code_revision. theme_fields is an advanced file/asset interface; do not invent upload IDs.",
        implementation: Tools::CreateTheme,
        annotations: WRITE,
        risk: :administration,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_update_theme",
        title: "Update theme",
        description:
          "Updates theme metadata, component relationships, or advanced files/assets when the authenticated user may edit it. Set component:true to convert an existing non-default theme in place, preserving its ID and code; conversion removes incompatible relationships and resets palette/user-selectability. Attach components using parent_theme_ids (full replacement list); child_theme_ids also replaces the full list, so preserve existing components. enabled alone does not attach a component. Prefer discourse_set_theme_code for inline CSS/JavaScript; it chooses canonical paths and checks revision and compilation.",
        implementation: Tools::UpdateTheme,
        annotations: WRITE,
        risk: :administration,
        default_enabled: true,
      )
    end

    def register_theme_management_tools(registry)
      register_tool(
        registry,
        "discourse_list_themes",
        title: "List themes",
        description: "Lists installed themes and components. Requires administrator access.",
        implementation: Tools::ListThemes,
        annotations: READ_ONLY,
        risk: :administration,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_delete_theme",
        title: "Delete theme",
        description:
          "Deletes a theme and its component links. Requires edit permission, the current name, and confirmation. Default and system themes cannot be deleted.",
        implementation: Tools::DeleteTheme,
        annotations: DESTRUCTIVE,
        risk: :administration,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_install_theme",
        title: "Install theme",
        description:
          "Installs executable theme code from exactly one repository URL or base64 archive. Requires administrator access and confirmation. Repository installs always run migrations and require confirm_run_migrations. Archive migrations are opt-in. Archive component imports default to none; merge and sync require run_migrations and confirm_run_migrations. Only archives can replace an existing theme; confirm its current name before replacement. Returns a theme summary without source code and reports any archive components that could not be imported.",
        implementation: Tools::InstallTheme,
        defer: true,
        annotations: EXTERNAL_SIDE_EFFECT.merge(destructiveHint: true),
        risk: :administration,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_sync_remote_theme",
        title: "Sync remote theme",
        description:
          "Checks a theme repository for updates or installs its latest code. Requires edit permission. Updating runs migrations and requires both code and migration confirmation. Checking also updates stored remote-version metadata. Returns a theme summary. When completing a pending installation, also reports skipped components with their errors.",
        implementation: Tools::SyncRemoteTheme,
        defer: true,
        annotations: EXTERNAL_SIDE_EFFECT.merge(destructiveHint: true),
        risk: :administration,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_upload_theme_asset",
        title: "Upload theme asset",
        description:
          "Uploads base64 asset data for use in a theme. Requires administrator access. Returns an unattached upload ID; use discourse_update_theme to attach it to a theme field. Site upload and MCP request-size limits apply.",
        implementation: Tools::UploadThemeAsset,
        defer: true,
        annotations: WRITE,
        risk: :administration,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_update_theme_setting",
        title: "Update theme setting",
        description:
          "Sets a declared theme setting or restores its declared default. Requires edit permission. Use pipe-separated strings for list settings and arrays of objects for object settings. Reverting requires confirm and must omit value.",
        implementation: Tools::UpdateThemeSetting,
        annotations: WRITE,
        risk: :administration,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_update_theme_translations",
        title: "Update theme translations",
        description:
          "Updates declared theme translations for one locale. Requires edit permission and the current theme name. Unknown keys reject the whole batch.",
        implementation: Tools::UpdateThemeTranslations,
        annotations: WRITE,
        risk: :administration,
        default_enabled: true,
      )
    end

    def register_group_tools(registry)
      register_tool(
        registry,
        "discourse_list_groups",
        title: "List groups",
        description: "Lists groups visible to the authenticated user.",
        implementation: Tools::ListGroups,
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_get_group",
        title: "Get group",
        description: "Gets safe details and caller capabilities for one visible group.",
        implementation: Tools::GetGroup,
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_list_group_members",
        title: "List group members",
        description: "Lists members and owners when the authenticated user may see them.",
        implementation: Tools::ListGroupMembers,
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_list_group_membership_requests",
        title: "List group membership requests",
        description: "Lists pending requests for a group the authenticated user may manage.",
        implementation: Tools::ListGroupMembershipRequests,
        annotations: READ_ONLY,
        default_enabled: true,
      )

      register_tool(
        registry,
        "discourse_create_group",
        title: "Create group",
        description: "Creates a group and returns its ID and name. Requires group creation rights.",
        implementation: Tools::CreateGroup,
        annotations: WRITE,
        risk: :administration,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_update_group",
        title: "Update group",
        description:
          "Updates the group settings the authenticated user may change. " \
            "Fields the user cannot change are ignored.",
        implementation: Tools::UpdateGroup,
        annotations: WRITE,
        risk: :administration,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_delete_group",
        title: "Delete group",
        description:
          "Deletes a group after confirming its current name. Administrators only. " \
            "Automatic groups cannot be deleted.",
        implementation: Tools::DeleteGroup,
        annotations: DESTRUCTIVE,
        risk: :destructive,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_manage_group_members",
        title: "Manage group members",
        description:
          "Adds or removes members of a group the authenticated user may manage. " \
            "Provide exactly one of usernames, user_ids, or user_emails. " \
            "The user_emails selector requires permission to view email addresses.",
        implementation: Tools::ManageGroupMembers,
        annotations: WRITE,
        risk: :administration,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_invite_group_members",
        title: "Invite group members by email",
        description:
          "Adds existing accounts that match an address and invites the rest to the forum " \
            "with the group preassigned. Requires permission to view email addresses.",
        implementation: Tools::InviteGroupMembers,
        annotations: EXTERNAL_SIDE_EFFECT,
        risk: :external_side_effect,
      )
      register_tool(
        registry,
        "discourse_manage_group_owners",
        title: "Manage group owners",
        description:
          "Grants or revokes group ownership. Adding an owner also adds them as a member. " \
            "Automatic groups cannot be changed.",
        implementation: Tools::ManageGroupOwners,
        annotations: WRITE,
        risk: :administration,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_manage_group_membership",
        title: "Manage own group membership",
        description:
          "Joins a group that allows public admission, leaves a group that allows public exit, " \
            "or requests membership with a reason.",
        implementation: Tools::ManageGroupMembership,
        annotations: WRITE,
        risk: :write,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_handle_group_membership_request",
        title: "Handle group membership request",
        description:
          "Approves or denies one pending membership request for a group the authenticated " \
            "user may manage. Approving adds the requester to the group.",
        implementation: Tools::HandleGroupMembershipRequest,
        annotations: WRITE,
        risk: :administration,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_list_group_posts",
        title: "List group posts",
        description: "Lists visible public-topic posts authored by members of a visible group.",
        implementation: Tools::ListGroupPosts,
        annotations: READ_ONLY,
        default_enabled: true,
      )
    end

    def register_user_administration_tools(registry)
      register_tool(
        registry,
        "discourse_list_users",
        title: "List users",
        description: "Lists and filters users visible through Discourse's staff user directory.",
        implementation: Tools::ListUsers,
        annotations: READ_ONLY,
        risk: :administration,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_create_user",
        title: "Create user",
        description:
          "Creates a user as an administrator. Registrations must be open. Supply the site's invite code if required and required user fields keyed by field ID. Missing-field errors identify the field name and ID.",
        implementation: Tools::CreateUser,
        annotations: EXTERNAL_SIDE_EFFECT,
        risk: :administration,
      )
      register_tool(
        registry,
        "discourse_manage_user_activation",
        title: "Manage user activation",
        description:
          "Activates, approves, activates and approves, or deactivates an eligible user.",
        implementation: Tools::ManageUserActivation,
        annotations: {
          readOnlyHint: false,
          destructiveHint: true,
          idempotentHint: true,
          openWorldHint: true,
        },
        risk: :administration,
      )
    end

    def register_resources(registry)
      register_resource_template(
        registry,
        "discourse.topic",
        title: "Discourse topic",
        description: "A topic visible to the authenticated user.",
        implementation: Resources::Topic,
        input_schema:
          object_schema(
            { uri: SchemaDefinition.string(pattern: "^discourse://topic/[0-9]+$") },
            required: %w[uri],
          ),
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_resource_template(
        registry,
        "discourse.post",
        title: "Discourse post",
        description: "A post visible to the authenticated user.",
        implementation: Resources::Post,
        input_schema:
          object_schema(
            { uri: SchemaDefinition.string(pattern: "^discourse://post/[0-9]+$") },
            required: %w[uri],
          ),
        annotations: READ_ONLY,
        default_enabled: true,
      )
    end

    def register_prompts(registry)
      register_prompt(
        registry,
        "discourse.research_topic",
        title: "Research discussions",
        description: "Builds a prompt for researching visible Discourse discussions.",
        implementation: Prompts::ResearchTopic,
        input_schema:
          object_schema(
            { question: SchemaDefinition.string(min_length: 1, max_length: 1000) },
            required: %w[question],
          ),
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_prompt(
        registry,
        "discourse.draft_reply",
        title: "Draft a reply",
        description: "Builds a prompt for drafting a grounded reply to a visible topic.",
        implementation: Prompts::DraftReply,
        input_schema:
          object_schema(
            {
              topic_id: SchemaDefinition.integer(minimum: 1),
              instructions: SchemaDefinition.string(max_length: 1000),
            },
            required: %w[topic_id],
          ),
        annotations: READ_ONLY,
        default_enabled: true,
      )
    end
  end

  module Resources
    class Topic
      REQUIRED_SCOPES = [Scopes::CONTENT_READ].freeze

      def self.call(uri:, request_context:)
        id = uri.delete_prefix("discourse://topic/").to_i
        topic = ::Topic.find_by(id: id)
        if topic.blank? || !request_context.guardian.can_see?(topic)
          raise ToolError, "Resource not found"
        end
        ToolHelpers.ensure_private_message_scope!(topic, request_context, access: :read)
        {
          uri: uri,
          mimeType: "application/json",
          text: JSON.generate(ToolHelpers.topic_json(topic, request_context.guardian)),
        }
      end
    end

    class Post
      REQUIRED_SCOPES = [Scopes::CONTENT_READ].freeze

      def self.call(uri:, request_context:)
        id = uri.delete_prefix("discourse://post/").to_i
        post = ::Post.secured(request_context.guardian).find_by(id: id)
        if post.blank? || !request_context.guardian.can_see?(post)
          raise ToolError, "Resource not found"
        end
        ToolHelpers.ensure_private_message_scope!(post.topic, request_context, access: :read)
        { uri: uri, mimeType: "application/json", text: JSON.generate(ToolHelpers.post_json(post)) }
      end
    end
  end

  module Prompts
    class ResearchTopic
      REQUIRED_SCOPES = [Scopes::CONTENT_READ].freeze

      def self.call(arguments:, request_context:)
        {
          description: "Research visible Discourse discussions",
          messages: [
            {
              role: "user",
              content: {
                type: "text",
                text:
                  "Research this question using Discourse search and topic resources. Cite canonical topic and post URLs: #{arguments.fetch("question")}",
              },
            },
          ],
        }
      end
    end

    class DraftReply
      REQUIRED_SCOPES = [Scopes::CONTENT_READ].freeze

      def self.call(arguments:, request_context:)
        topic = ::Topic.find_by(id: arguments.fetch("topic_id").to_i)
        if topic.blank? || !request_context.guardian.can_see?(topic)
          raise ToolError, "Topic not found"
        end
        ToolHelpers.ensure_private_message_scope!(topic, request_context, access: :read)
        {
          description: "Draft a reply to #{topic.title}",
          messages: [
            {
              role: "user",
              content: {
                type: "text",
                text:
                  "Read discourse://topic/#{topic.id} and draft a helpful reply. Do not post it. #{arguments["instructions"]}",
              },
            },
          ],
        }
      end
    end
  end
end
