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
        "discourse_source_version",
        title: "Source version",
        description:
          "Reports the site's version, reported Git revision, local checkout revision, and whether tracked files have local edits. Use before inspecting source. Committed source is pinned to the reported revision, not latest main; this does not prove every running process has reloaded local changes. Administrator only.",
        implementation: Tools::SourceVersion,
        annotations: READ_ONLY,
        risk: :read,
        availability: -> { Tools::SourceSupport.available? },
        default_enabled: true,
      )
      mode = {
        type: "string",
        enum: %w[committed working_tree],
        description:
          "Defaults to committed: the site's reported revision. working_tree explicitly reads current tracked files on disk, including local edits.",
      }
      register_tool(
        registry,
        "discourse_read_source",
        title: "Read source",
        description:
          "Reads a bounded page of a tracked code/documentation file from the site's core repository. Files are limited to 2 MiB; pages are limited to 256 KiB and 400 lines. Defaults to the reported Git revision with a commit-pinned GitHub reference. Optional working_tree mode is explicitly local, may differ from loaded processes, and has no matching public permalink. This is not shell access. Separate plugin checkouts and private configuration are unavailable. Administrator only.",
        implementation: Tools::ReadSource,
        input_schema:
          object_schema(
            {
              path: {
                type: "string",
                minLength: 1,
                maxLength: 1000,
              },
              mode: mode,
              start_line: {
                type: "integer",
                minimum: 1,
              },
              max_lines: {
                type: "integer",
                minimum: 1,
                maximum: 400,
              },
            },
            required: %w[path],
          ),
        annotations: READ_ONLY,
        risk: :read,
        availability: -> { Tools::SourceSupport.available? },
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_search_source",
        title: "Search source",
        description:
          "Searches tracked source files for a literal string, with bounded results and line numbers. Defaults to the site's reported Git revision. Use discourse_read_source for surrounding code; choose working_tree explicitly to inspect local edits. Broad queries may require narrowing. Administrator only.",
        implementation: Tools::SearchSource,
        input_schema:
          object_schema(
            {
              query: {
                type: "string",
                minLength: 3,
                maxLength: 200,
              },
              mode: mode,
              max_results: {
                type: "integer",
                minimum: 1,
                maximum: 50,
              },
            },
            required: %w[query],
          ),
        annotations: READ_ONLY,
        risk: :read,
        availability: -> { Tools::SourceSupport.available? },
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
        availability: -> { Tools::AuthoringGuideSupport.available? },
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_read_authoring_guide",
        title: "Read authoring guide",
        description:
          "Reads a bounded page of a local Markdown skill, companion reference, or developer guide under .skills/ or docs/developer-guides/, including untracked guides. Unlike source tools, guides do not require Git tracking. Paths are repository-relative; resolve links relative to the document's directory. Follow next_line for more. These are authoring instructions, not proof of installed runtime behavior. Local CLI commands described in guides are not available through this tool; report verification limits honestly. Administrator only.",
        implementation: Tools::ReadAuthoringGuide,
        input_schema:
          object_schema(
            {
              path: {
                type: "string",
                minLength: 1,
                maxLength: 1000,
              },
              start_line: {
                type: "integer",
                minimum: 1,
              },
              max_lines: {
                type: "integer",
                minimum: 1,
                maximum: 400,
              },
            },
            required: %w[path],
          ),
        annotations: READ_ONLY,
        risk: :read,
        availability: -> { Tools::AuthoringGuideSupport.available? },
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
        input_schema: object_schema,
        annotations: READ_ONLY,
        risk: :administration,
        default_enabled: true,
      )

      scalar_filter = {
        anyOf: [{ type: "string", maxLength: 250 }, { type: "number" }, { type: "boolean" }],
      }
      date = { type: "string", pattern: "^[0-9]{4}-[0-9]{2}-[0-9]{2}$", maxLength: 10 }
      register_tool(
        registry,
        "discourse_get_report",
        title: "Get report",
        description:
          "Retrieves one report from the caller's current report catalog. Requires staff access; admin-only reports and related items retain their normal restrictions. Dates use YYYY-MM-DD and default to the last 30 days ending on end_date or today. Date ranges cannot exceed 366 days. Filters accept scalar values or arrays, as supported by each report. limit bounds rows only where the report supports it; omitting it preserves that report's default. cache opts into the existing report cache and requires administrator access; include_related_items defaults to false. This runs registered reports, not arbitrary SQL.",
        implementation: Tools::GetReport,
        defer: true,
        input_schema:
          object_schema(
            {
              report_type: {
                type: "string",
                minLength: 1,
                maxLength: 100,
                pattern: "^[a-z0-9_-]+$",
                not: {
                  pattern: "[^a-z0-9_-]",
                },
              },
              start_date: date,
              end_date: date,
              facets: {
                type: "array",
                maxItems: 20,
                items: {
                  type: "string",
                  minLength: 1,
                  maxLength: 50,
                },
              },
              filters: {
                type: "object",
                maxProperties: 20,
                propertyNames: {
                  minLength: 1,
                  maxLength: 100,
                },
                additionalProperties: {
                  anyOf: [scalar_filter, { type: "array", maxItems: 100, items: scalar_filter }],
                },
              },
              limit: {
                type: "integer",
                minimum: 1,
                maximum: Tools::GetReport::MAX_LIMIT,
              },
              cache: {
                type: "boolean",
              },
              include_related_items: {
                type: "boolean",
              },
            },
            required: %w[report_type],
          ),
        annotations: READ_ONLY,
        risk: :administration,
        default_enabled: true,
      )
    end

    def register_webhook_tools(registry)
      id = { type: "integer", minimum: 1 }
      boolean = { type: "boolean" }
      ids = { type: "array", maxItems: 100, uniqueItems: true, items: id }
      fingerprint = { type: "string", minLength: 64, maxLength: 64, pattern: "^[a-f0-9]{64}$" }
      pagination = {
        limit: {
          type: "integer",
          minimum: 1,
          maximum: Tools::WebHookSupport::PAGE_LIMIT,
        },
        offset: {
          type: "integer",
          minimum: 0,
          maximum: 1_000_000,
        },
      }
      identity = { webhook_id: id, expected_destination_fingerprint: fingerprint }
      attributes = {
        payload_url: {
          type: "string",
          minLength: 1,
          maxLength: 2_048,
        },
        content_type: {
          type: "string",
          enum: %w[application/json application/x-www-form-urlencoded],
        },
        secret: {
          type: "string",
          maxLength: 1_024,
        },
        active: boolean,
        verify_certificate: boolean,
        wildcard_web_hook: boolean,
        event_type_ids: ids,
        category_ids: ids,
        tag_ids: ids,
        group_ids: ids,
        confirm_activate: boolean,
        confirm_wildcard: boolean,
        confirm_insecure_http: boolean,
        confirm_disable_tls_verification: boolean,
      }
      register_tool(
        registry,
        "discourse_list_webhooks",
        title: "List webhooks",
        description:
          "Lists administrator-only webhook configurations, ordered by ID. Destination paths, queries, URL credentials, and signing secrets are omitted. Use the returned destination fingerprint for mutations. Relationship ID lists are capped at 100 and report truncation. include_catalog returns available event types and content types.",
        implementation: Tools::ListWebhooks,
        input_schema:
          object_schema(
            pagination.merge(
              active: boolean,
              delivery_status: {
                type: "string",
                enum: %w[inactive failed successful disabled],
              },
              include_catalog: boolean,
            ),
          ),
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
        input_schema:
          object_schema({ webhook_id: id, include_catalog: boolean }, required: %w[webhook_id]),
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
        input_schema:
          object_schema(
            pagination.merge(
              webhook_id: id,
              status: {
                type: "string",
                enum: %w[all successful failed],
              },
              include_content: boolean,
              confirm_sensitive_content: boolean,
              content_limit: {
                type: "integer",
                minimum: 100,
                maximum: Tools::WebHookSupport::MAX_CONTENT_LENGTH,
              },
            ),
            required: %w[webhook_id],
          ),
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
        input_schema:
          object_schema(
            attributes.merge(confirm_external_delivery: boolean),
            required: %w[payload_url content_type confirm_external_delivery],
          ),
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
        input_schema:
          object_schema(
            attributes.merge(identity).merge(
              expected_active: boolean,
              confirm_external_delivery: boolean,
              confirm_update: boolean,
              confirm_scope_replacement: boolean,
              confirm_clear_secret: boolean,
            ),
            required: %w[
              webhook_id
              expected_destination_fingerprint
              expected_active
              confirm_update
            ],
          ),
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
        input_schema:
          object_schema(
            identity.merge(confirm_delete: boolean),
            required: %w[webhook_id expected_destination_fingerprint confirm_delete],
          ),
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
        input_schema:
          object_schema(
            identity.merge(confirm_external_request: boolean),
            required: %w[webhook_id expected_destination_fingerprint confirm_external_request],
          ),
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
        input_schema:
          object_schema(
            identity.merge(
              event_id: id,
              expected_event_status: {
                type: "integer",
                minimum: -1,
                maximum: 999,
              },
              confirm_redelivery: boolean,
            ),
            required: %w[
              webhook_id
              event_id
              expected_destination_fingerprint
              expected_event_status
              confirm_redelivery
            ],
          ),
        annotations: EXTERNAL_SIDE_EFFECT,
        risk: :administration,
      )
    end

    def register_tag_group_tools(registry)
      id = { type: "integer", minimum: 1 }
      name = { type: "string", minLength: 1, maxLength: 100 }
      selector = {
        oneOf: [
          object_schema({ id: }, required: %w[id]),
          object_schema({ name: }, required: %w[name]),
        ],
      }
      attributes = {
        name:,
        tags: {
          type: "array",
          maxItems: 1000,
          items: selector,
        },
        parent_tag: {
          anyOf: [selector, { type: "null" }],
        },
        one_per_topic: {
          type: "boolean",
        },
        permissions: {
          type: "object",
          minProperties: 1,
          maxProperties: 1000,
          propertyNames: {
            pattern: "^(0|[1-9][0-9]*)$",
            # $ can match before a trailing newline
            not: {
              pattern: "[^0-9]",
            },
          },
          additionalProperties: {
            type: "string",
            enum: %w[full readonly],
          },
        },
        allow_tag_creation: {
          type: "boolean",
        },
      }
      register_tool(
        registry,
        "discourse_search_tag_groups",
        title: "Search tag groups",
        description:
          "Searches visible tag groups and visible member tags. Omits staff configuration. q and names combine; q supports SQL LIKE wildcards. truncated signals possible additional results.",
        implementation: Tools::SearchTagGroups,
        input_schema:
          object_schema(
            {
              q: {
                type: "string",
                maxLength: 250,
              },
              names: {
                type: "array",
                minItems: 1,
                maxItems: 100,
                items: name,
              },
              limit: {
                type: "integer",
                minimum: 1,
                maximum: 1000,
              },
            },
          ),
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
        input_schema:
          object_schema(
            {
              limit: {
                type: "integer",
                minimum: 1,
                maximum: 100,
              },
              offset: {
                type: "integer",
                minimum: 0,
                maximum: 1_000_000,
              },
            },
          ),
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
        input_schema: object_schema({ tag_group_id: id }, required: %w[tag_group_id]),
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
        input_schema: object_schema(attributes, required: %w[name]),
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
        input_schema: object_schema(attributes.merge(tag_group_id: id), required: %w[tag_group_id]),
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
        input_schema:
          object_schema(
            { tag_group_id: id, expected_name: name, confirm: { type: "boolean" } },
            required: %w[tag_group_id expected_name confirm],
          ),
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
        title: "Get category",
        description: "Reads category details needed for category management.",
        implementation: Tools::GetCategory,
        input_schema:
          object_schema(
            { category_id: { type: "integer", minimum: 1 } },
            required: %w[category_id],
          ),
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
        input_schema:
          object_schema(
            {
              name: {
                type: "string",
                minLength: 1,
                maxLength: Tools::CreateCategory::MAX_NAME_LENGTH,
              },
              color: {
                type: "string",
                pattern: "^(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{6})$",
              },
              text_color: {
                type: "string",
                pattern: "^(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{6})$",
              },
              emoji: {
                type: "string",
                minLength: 1,
                maxLength: Tools::CreateCategory::MAX_STYLE_VALUE_LENGTH,
                description:
                  "Emoji shortcode name without surrounding colons, for example dog or paw_prints. Colon-wrapped names are normalized.",
              },
              icon: {
                type: "string",
                minLength: 1,
                maxLength: Tools::CreateCategory::MAX_STYLE_VALUE_LENGTH,
              },
              parent_category_id: {
                type: "integer",
                minimum: 1,
              },
              description: {
                type: "string",
                maxLength: Tools::CreateCategory::MAX_DESCRIPTION_LENGTH,
              },
            },
            required: %w[name],
          ),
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
        input_schema:
          object_schema(
            {
              category_id: {
                type: "integer",
                minimum: 1,
              },
              name: {
                type: "string",
                minLength: 1,
                maxLength: Tools::UpdateCategory::MAX_NAME_LENGTH,
              },
              slug: {
                type: "string",
                minLength: 1,
                maxLength: 255,
              },
              color: {
                type: "string",
                pattern: "^(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{6})$",
              },
              text_color: {
                type: "string",
                pattern: "^(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{6})$",
              },
              emoji: {
                type: "string",
                minLength: 1,
                maxLength: Tools::UpdateCategory::MAX_STYLE_VALUE_LENGTH,
                description:
                  "Emoji shortcode name without surrounding colons, for example dog or paw_prints. Colon-wrapped names are normalized.",
              },
              icon: {
                type: "string",
                minLength: 1,
                maxLength: Tools::UpdateCategory::MAX_STYLE_VALUE_LENGTH,
              },
              parent_category_id: {
                type: %w[integer null],
                minimum: 1,
              },
              description: {
                type: "string",
                maxLength: Tools::UpdateCategory::MAX_DESCRIPTION_LENGTH,
              },
            },
            required: %w[category_id],
          ),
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
        input_schema:
          object_schema(
            {
              category_id: {
                type: "integer",
                minimum: 1,
              },
              expected_name: {
                type: "string",
                minLength: 1,
                maxLength: Tools::UpdateCategory::MAX_NAME_LENGTH,
              },
              confirm: {
                type: "boolean",
              },
            },
            required: %w[category_id expected_name confirm],
          ),
        annotations: DESTRUCTIVE,
        risk: :destructive,
        default_enabled: true,
      )
    end

    def register_read_tools(registry)
      register_tool(
        registry,
        "discourse_current_user_get",
        title: "Get current user",
        description:
          "Returns the authenticated Discourse user, granted scopes, and MCP server URI.",
        implementation: Tools::CurrentUser,
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_search",
        title: "Search Discourse",
        description:
          "Searches topics and posts visible to the authenticated user using Discourse search syntax.",
        implementation: Tools::Search,
        input_schema:
          object_schema(
            {
              query: {
                type: "string",
                minLength: 1,
                maxLength: 500,
              },
              max_results: {
                type: "integer",
                minimum: 1,
                maximum: 50,
                default: 10,
              },
            },
            required: %w[query],
          ),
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
        input_schema:
          object_schema(
            {
              filter: {
                type: "string",
                maxLength: 1_000,
              },
              view: {
                type: "string",
                enum: %w[filtered top hot],
                default: "filtered",
              },
              top_period: {
                type: "string",
                enum: Tools::FilterTopics::TOP_PERIODS,
              },
              page: {
                type: "integer",
                minimum: 0,
                default: 0,
              },
              per_page: {
                type: "integer",
                minimum: 1,
                maximum: 50,
                default: 20,
              },
            },
          ),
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
        input_schema:
          object_schema(
            {
              query: {
                type: "string",
                minLength: 1,
                maxLength: 500,
              },
              page: {
                type: "integer",
                minimum: 1,
                maximum: 10,
                default: 1,
              },
            },
            required: %w[query],
          ),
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
        input_schema:
          object_schema(
            {
              topic_id: {
                type: "integer",
                minimum: 1,
              },
              selection_mode: {
                type: "string",
                enum: %w[latest earliest post_ids around_post usernames],
              },
              limit: {
                type: "integer",
                minimum: 1,
                maximum: 50,
              },
              post_ids: {
                type: "array",
                items: {
                  type: "integer",
                  minimum: 1,
                },
                minItems: 1,
                maxItems: 50,
              },
              post_number: {
                type: "integer",
                minimum: 1,
              },
              usernames: {
                type: "array",
                items: {
                  type: "string",
                  minLength: 1,
                  maxLength: 60,
                },
                minItems: 1,
                maxItems: 50,
              },
              replies_only: {
                type: "boolean",
              },
            },
            required: %w[topic_id selection_mode],
          ),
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
        input_schema:
          object_schema(
            {
              post_id: {
                type: "integer",
                minimum: 1,
              },
              mode: {
                type: "string",
                enum: %w[reply_ids direct_replies reply_history],
                default: "reply_ids",
              },
              after_post_number: {
                type: "integer",
                minimum: 0,
              },
            },
            required: %w[post_id],
          ),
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
        input_schema:
          object_schema(
            { before_post_id: { type: "integer", minimum: 1 }, replies_only: { type: "boolean" } },
          ),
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
        input_schema:
          object_schema(
            {
              topic_id: {
                type: "integer",
                minimum: 1,
              },
              from: {
                type: "string",
                pattern: "^[0-9]{4}-[0-9]{2}-[0-9]{2}$",
              },
              to: {
                type: "string",
                pattern: "^[0-9]{4}-[0-9]{2}-[0-9]{2}$",
              },
            },
            required: %w[topic_id],
          ),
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
        input_schema:
          object_schema(
            {
              period: {
                type: "string",
                enum: %w[daily weekly monthly quarterly yearly all],
              },
              order: {
                type: "string",
                pattern: "^[a-z0-9_]+$",
              },
              ascending: {
                type: "boolean",
              },
              group: {
                type: "string",
                minLength: 1,
              },
              page: {
                type: "integer",
                minimum: 0,
                maximum: Tools::ListDirectoryItems::PAGE_LIMIT,
                default: 0,
              },
              limit: {
                type: "integer",
                minimum: 1,
                maximum: Tools::ListDirectoryItems::PAGE_SIZE,
                default: Tools::ListDirectoryItems::PAGE_SIZE,
              },
              name: {
                type: "string",
              },
              username: {
                type: "string",
              },
              exclude_groups: {
                type: "array",
                items: {
                  type: "string",
                  minLength: 1,
                },
                maxItems: 50,
              },
              exclude_usernames: {
                type: "array",
                items: {
                  type: "string",
                  minLength: 1,
                },
                maxItems: 100,
              },
            },
            required: %w[period],
          ),
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_read_topic",
        title: "Read topic",
        description: "Reads a topic and a bounded set of posts visible to the authenticated user.",
        implementation: Tools::GetTopic,
        input_schema:
          object_schema(
            {
              topic_id: {
                type: "integer",
                minimum: 1,
              },
              post_limit: {
                type: "integer",
                minimum: 1,
                maximum: 50,
                default: 5,
              },
              start_post_number: {
                type: "integer",
                minimum: 1,
              },
            },
            required: %w[topic_id],
          ),
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_read_post",
        title: "Read post",
        description: "Reads one visible post.",
        implementation: Tools::GetPost,
        input_schema:
          object_schema({ post_id: { type: "integer", minimum: 1 } }, required: %w[post_id]),
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_topic_list",
        title: "List topics",
        description: "Lists recent topics visible to the authenticated user.",
        implementation: Tools::ListTopics,
        input_schema: object_schema({ limit: { type: "integer", minimum: 1, maximum: 50 } }),
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_category_list",
        title: "List categories",
        description: "Lists the visible category hierarchy.",
        implementation: Tools::ListCategories,
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_tag_list",
        title: "List tags",
        description: "Lists visible tags ordered by usage.",
        implementation: Tools::ListTags,
        input_schema: object_schema({ limit: { type: "integer", minimum: 1, maximum: 200 } }),
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_get_user",
        title: "Get user",
        description: "Reads a user profile visible to the authenticated user.",
        implementation: Tools::GetUser,
        input_schema:
          object_schema(
            { username: { type: "string", minLength: 1, maxLength: 60 } },
            required: %w[username],
          ),
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_list_user_posts",
        title: "List user posts",
        description: "Lists a user's visible topics and replies with zero-based pagination.",
        implementation: Tools::ListUserPosts,
        input_schema:
          object_schema(
            {
              username: {
                type: "string",
                minLength: 1,
                maxLength: 60,
              },
              page: {
                type: "integer",
                minimum: 0,
              },
              limit: {
                type: "integer",
                minimum: 1,
                maximum: 50,
              },
            },
            required: %w[username],
          ),
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_get_user_summary",
        title: "Get user summary",
        description: "Returns profile-visible aggregate activity for a user.",
        implementation: Tools::GetUserSummary,
        input_schema:
          object_schema(
            { username: { type: "string", minLength: 1, maxLength: 60 } },
            required: %w[username],
          ),
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_list_user_actions",
        title: "List user actions",
        description: "Lists a user's visible activity using named action types.",
        implementation: Tools::ListUserActions,
        input_schema:
          object_schema(
            {
              username: {
                type: "string",
                minLength: 1,
                maxLength: 60,
              },
              acting_username: {
                type: "string",
                minLength: 1,
                maxLength: 60,
              },
              action_types: {
                type: "array",
                items: {
                  type: "string",
                  enum: Tools::ListUserActions::ACTION_TYPES.keys,
                },
                minItems: 1,
                uniqueItems: true,
              },
              offset: {
                type: "integer",
                minimum: 0,
              },
              limit: {
                type: "integer",
                minimum: 1,
                maximum: 100,
              },
            },
            required: %w[username],
          ),
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_get_draft",
        title: "Get draft",
        description: "Retrieves one of the authenticated user's drafts by key.",
        implementation: Tools::GetDraft,
        input_schema:
          object_schema(
            {
              draft_key: {
                type: "string",
                minLength: 1,
                maxLength: 40,
              },
              sequence: {
                type: "integer",
                minimum: 0,
              },
            },
            required: %w[draft_key],
          ),
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_bookmark_list",
        title: "List bookmarks",
        description: "Lists the authenticated user's bookmarks.",
        implementation: Tools::ListBookmarks,
        input_schema: object_schema({ limit: { type: "integer", minimum: 1, maximum: 100 } }),
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_notification_list",
        title: "List notifications",
        description: "Lists the authenticated user's notifications.",
        implementation: Tools::ListNotifications,
        input_schema: object_schema({ limit: { type: "integer", minimum: 1, maximum: 100 } }),
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_list_private_messages",
        title: "List private messages",
        description: "Lists a personal or group private-message mailbox visible to the user.",
        implementation: Tools::ListPrivateMessages,
        input_schema:
          object_schema(
            {
              username: {
                type: "string",
                minLength: 1,
                maxLength: 60,
              },
              mailbox: {
                type: "string",
                enum: Tools::ListPrivateMessages::MAILBOXES,
                default: "inbox",
              },
              group_name: {
                type: "string",
                minLength: 1,
                maxLength: 100,
              },
              page: {
                type: "integer",
                minimum: 0,
                default: 0,
              },
              per_page: {
                type: "integer",
                minimum: 1,
                maximum: 100,
                default: 30,
              },
            },
          ),
        annotations: READ_ONLY,
      )
      register_tool(
        registry,
        "discourse_read_private_message",
        title: "Read private message",
        description: "Reads a private message visible to the authenticated user.",
        implementation: Tools::ReadPrivateMessage,
        input_schema:
          object_schema(
            {
              topic_id: {
                type: "integer",
                minimum: 1,
              },
              post_limit: {
                type: "integer",
                minimum: 1,
                maximum: 50,
                default: 5,
              },
              start_post_number: {
                type: "integer",
                minimum: 1,
              },
            },
            required: %w[topic_id],
          ),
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
        input_schema:
          object_schema(
            {
              title: {
                type: "string",
                minLength: 1,
                maxLength: 300,
              },
              raw: {
                type: "string",
                minLength: 1,
                maxLength: 30_000,
              },
              category_id: {
                type: "integer",
              },
              tags: {
                type: "array",
                items: {
                  type: "string",
                },
                maxItems: 10,
              },
              author_username: {
                type: "string",
                minLength: 1,
                maxLength: 60,
              },
            },
            required: %w[title raw],
          ),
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
        input_schema:
          object_schema(
            {
              topic_id: {
                type: "integer",
                minimum: 1,
              },
              raw: {
                type: "string",
                minLength: 1,
                maxLength: 30_000,
              },
              reply_to_post_number: {
                type: "integer",
                minimum: 1,
              },
              author_username: {
                type: "string",
                minLength: 1,
                maxLength: 60,
              },
            },
            required: %w[topic_id raw],
          ),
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
        input_schema:
          object_schema(
            {
              post_id: {
                type: "integer",
                minimum: 1,
              },
              raw: {
                type: "string",
                minLength: 1,
                maxLength: 30_000,
              },
              edit_reason: {
                type: "string",
                maxLength: 500,
              },
            },
            required: %w[post_id raw],
          ),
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
        input_schema:
          object_schema(
            {
              topic_id: {
                type: "integer",
                minimum: 1,
              },
              title: {
                type: "string",
                minLength: 1,
                maxLength: 300,
              },
              category_id: {
                type: "integer",
                minimum: 0,
              },
              tags: {
                type: "array",
                items: {
                  type: "string",
                  minLength: 1,
                  maxLength: 100,
                },
                maxItems: 10,
              },
              featured_link: {
                type: "string",
                maxLength: 2_048,
              },
              original_title: {
                type: "string",
                maxLength: 300,
              },
              original_tags: {
                type: "array",
                items: {
                  type: "string",
                  minLength: 1,
                  maxLength: 100,
                },
                maxItems: 10,
              },
            },
            required: %w[topic_id],
          ),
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
        input_schema:
          object_schema(
            {
              username: {
                type: "string",
                minLength: 1,
                maxLength: 60,
              },
              name: {
                type: "string",
                maxLength: 255,
              },
              bio_raw: {
                type: "string",
                maxLength: 3_000,
              },
              location: {
                type: "string",
                maxLength: 1_000,
              },
              website: {
                type: "string",
                maxLength: 2_048,
              },
              title: {
                type: "string",
                maxLength: 255,
              },
              date_of_birth: {
                type: "string",
                format: "date",
              },
              locale: {
                type: "string",
                maxLength: 20,
              },
              profile_background_upload_url: {
                type: "string",
                maxLength: 2_048,
              },
              card_background_upload_url: {
                type: "string",
                maxLength: 2_048,
              },
              upload_id: {
                type: "integer",
                minimum: 1,
              },
            },
            required: %w[username],
          ),
        annotations: WRITE,
        risk: :write,
      )
      register_tool(
        registry,
        "discourse_upload_file",
        title: "Upload file",
        description: "Uploads base64 data or a remote HTTP(S) file for the authenticated user.",
        implementation: Tools::UploadFile,
        input_schema:
          object_schema(
            {
              upload_type: {
                type: "string",
                enum: Tools::UploadFile::UPLOAD_TYPES,
              },
              image_data: {
                type: "string",
                minLength: 1,
              },
              url: {
                type: "string",
                minLength: 1,
                maxLength: 2_048,
              },
              filename: {
                type: "string",
                minLength: 1,
                maxLength: 255,
              },
              user_id: {
                type: "integer",
                minimum: 1,
              },
            },
            required: %w[upload_type],
          ),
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
        input_schema:
          object_schema(
            {
              title: {
                type: "string",
                minLength: 1,
                maxLength: 300,
              },
              raw: {
                type: "string",
                minLength: 1,
                maxLength: 30_000,
              },
              usernames: {
                type: "array",
                items: {
                  type: "string",
                  minLength: 1,
                  maxLength: 60,
                },
                maxItems: 100,
              },
              group_names: {
                type: "array",
                items: {
                  type: "string",
                  minLength: 1,
                  maxLength: 100,
                },
                maxItems: 100,
              },
              email_addresses: {
                type: "array",
                items: {
                  type: "string",
                  format: "email",
                },
                maxItems: 100,
              },
              author_username: {
                type: "string",
                minLength: 1,
                maxLength: 60,
              },
            },
            required: %w[title raw],
          ),
        annotations: EXTERNAL_SIDE_EFFECT,
        risk: :external_side_effect,
      )
      register_tool(
        registry,
        "discourse_reply_private_message",
        title: "Reply to private message",
        description: "Replies to a private message visible to the authenticated user.",
        implementation: Tools::ReplyPrivateMessage,
        input_schema:
          object_schema(
            {
              topic_id: {
                type: "integer",
                minimum: 1,
              },
              raw: {
                type: "string",
                minLength: 1,
                maxLength: 30_000,
              },
              reply_to_post_number: {
                type: "integer",
                minimum: 1,
              },
              author_username: {
                type: "string",
                minLength: 1,
                maxLength: 60,
              },
            },
            required: %w[topic_id raw],
          ),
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
        input_schema:
          object_schema(
            {
              topic_id: {
                type: "integer",
                minimum: 1,
              },
              username: {
                type: "string",
                minLength: 1,
                maxLength: 60,
              },
              group_name: {
                type: "string",
                minLength: 1,
                maxLength: 100,
              },
              email_address: {
                type: "string",
                format: "email",
              },
              notify_group_members: {
                type: "boolean",
              },
              custom_message: {
                type: "string",
                minLength: 1,
                maxLength: 3_000,
              },
              author_username: {
                type: "string",
                minLength: 1,
                maxLength: 60,
              },
            },
            required: %w[topic_id],
          ),
        annotations: EXTERNAL_SIDE_EFFECT,
        risk: :external_side_effect,
      )
      register_tool(
        registry,
        "discourse_post_set_deleted",
        title: "Delete or recover own post",
        description: "Deletes or recovers a post owned by the authenticated user.",
        implementation: Tools::SetPostDeleted,
        input_schema:
          object_schema(
            { post_id: { type: "integer", minimum: 1 }, deleted: { type: "boolean" } },
            required: %w[post_id deleted],
          ),
        annotations: DESTRUCTIVE,
        risk: :destructive,
      )
      register_tool(
        registry,
        "discourse_save_draft",
        title: "Save draft",
        description: "Creates or updates a draft for the authenticated user.",
        implementation: Tools::SaveDraft,
        input_schema:
          object_schema(
            {
              draft_key: {
                type: "string",
                minLength: 1,
                maxLength: 40,
              },
              reply: {
                type: "string",
                minLength: 1,
                maxLength: 50_000,
              },
              title: {
                type: "string",
                minLength: 1,
                maxLength: 300,
              },
              category_id: {
                type: "integer",
                minimum: 1,
              },
              tags: {
                type: "array",
                items: {
                  type: "string",
                  minLength: 1,
                  maxLength: 100,
                },
                maxItems: 10,
              },
              sequence: {
                type: "integer",
                minimum: 0,
                default: 0,
              },
              action: {
                type: "string",
                enum: %w[createTopic reply edit privateMessage],
              },
            },
            required: %w[draft_key reply],
          ),
        annotations: WRITE,
        risk: :write,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_delete_draft",
        title: "Delete draft",
        description: "Deletes one of the authenticated user's drafts at its current sequence.",
        implementation: Tools::DeleteDraft,
        input_schema:
          object_schema(
            {
              draft_key: {
                type: "string",
                minLength: 1,
                maxLength: 40,
              },
              sequence: {
                type: "integer",
                minimum: 0,
              },
            },
            required: %w[draft_key sequence],
          ),
        annotations: DESTRUCTIVE,
        risk: :destructive,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_user_status_set",
        title: "Set user status",
        description: "Sets or clears the authenticated user's status.",
        implementation: Tools::SetUserStatus,
        input_schema:
          object_schema(
            {
              clear: {
                type: "boolean",
              },
              description: {
                type: "string",
                maxLength: 100,
              },
              emoji: {
                type: "string",
                maxLength: 100,
              },
              ends_at: {
                type: "string",
                format: "date-time",
              },
            },
          ).merge(
            oneOf: [
              { properties: { clear: { const: true } }, required: %w[clear] },
              { properties: { clear: { enum: [false] } }, required: %w[description emoji] },
            ],
          ),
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
        input_schema:
          object_schema(
            {
              topic_id: {
                type: "integer",
                minimum: 1,
              },
              mode: {
                type: "string",
                enum: %w[category global unpin],
              },
            },
            required: %w[topic_id mode],
          ),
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
        input_schema:
          object_schema(
            { topic_id: { type: "integer", minimum: 1 }, closed: { type: "boolean" } },
            required: %w[topic_id closed],
          ),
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
        properties = {
          username: {
            type: "string",
            minLength: 1,
            maxLength: 255,
          },
          confirm: {
            type: "boolean",
            const: true,
            description:
              "Caller attests this specific moderation action was requested. This argument is not an interactive approval flow.",
          },
        }
        required = %w[username confirm]
        if restriction
          properties.merge!(
            duration_days: {
              type: "integer",
              minimum: 1,
              maximum: Tools::UserModerationSupport::MAX_DURATION_DAYS,
            },
            reason: {
              type: "string",
              minLength: 1,
              maxLength: 300,
            },
            message: {
              type: "string",
              maxLength: 2000,
              description:
                "Optional explanation for the user. Standard site moderation notices and audit logging still apply.",
            },
          )
          required.concat(%w[duration_days reason])
        end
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
          input_schema: object_schema(properties, required: required),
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
        input_schema:
          object_schema(
            {
              offset: {
                type: "integer",
                minimum: 0,
                default: 0,
              },
              status: {
                type: "string",
                enum: Tools::ModerationSupport::STATUSES,
                default: "pending",
              },
              type: {
                type: "string",
                minLength: 1,
                maxLength: 200,
              },
              topic_id: {
                type: "integer",
                minimum: 1,
              },
              category_id: {
                type: "integer",
                minimum: 1,
              },
              priority: {
                type: "string",
                enum: %w[low medium high],
              },
              username: {
                type: "string",
                minLength: 1,
                maxLength: 60,
              },
              reviewed_by: {
                type: "string",
                minLength: 1,
                maxLength: 60,
              },
              claimed_by: {
                type: "string",
                minLength: 1,
                maxLength: 60,
              },
              flagged_by: {
                type: "string",
                minLength: 1,
                maxLength: 60,
              },
              from_date: {
                type: "string",
                format: "date-time",
              },
              to_date: {
                type: "string",
                format: "date-time",
              },
              sort_order: {
                type: "string",
                enum: %w[score score_asc created_at created_at_asc],
              },
              score_type: {
                type: "string",
                minLength: 1,
                maxLength: 200,
              },
            },
          ),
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
        input_schema:
          object_schema(
            {
              offset: {
                type: "integer",
                minimum: 0,
                default: 0,
              },
              limit: {
                type: "integer",
                minimum: 1,
                maximum: 100,
                default: 100,
              },
            },
          ),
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
        input_schema:
          object_schema(
            {
              reviewable_id: {
                type: "integer",
                minimum: 1,
              },
              include_explanation: {
                type: "boolean",
              },
            },
            required: %w[reviewable_id],
          ),
        annotations: READ_ONLY,
        risk: :moderation,
      )
      register_tool(
        registry,
        "discourse_get_user_moderation_summary",
        title: "Get user moderation summary",
        description: "Returns staff-visible moderation counters for a user.",
        implementation: Tools::GetUserModerationSummary,
        input_schema:
          object_schema(
            { username: { type: "string", minLength: 1, maxLength: 60 } },
            required: %w[username],
          ),
        annotations: READ_ONLY,
        risk: :moderation,
      )
      register_tool(
        registry,
        "discourse_get_post_revision",
        title: "Get post revision",
        description: "Returns a post revision visible to the authenticated reviewer.",
        implementation: Tools::GetPostRevision,
        input_schema:
          object_schema(
            {
              post_id: {
                type: "integer",
                minimum: 1,
              },
              revision: {
                oneOf: [{ const: "latest" }, { type: "integer", minimum: 2 }],
                default: "latest",
              },
            },
            required: %w[post_id],
          ),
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
        input_schema:
          object_schema(
            {
              reviewable_id: {
                type: "integer",
                minimum: 1,
              },
              action_id: {
                type: "string",
                minLength: 1,
                maxLength: 200,
              },
              expected_version: {
                type: "integer",
                minimum: 0,
              },
              additional_fields: {
                type: "object",
                maxProperties: 20,
                propertyNames: {
                  pattern: "^[a-z0-9_]+$",
                },
                additionalProperties: {
                  oneOf: [
                    { type: "string", maxLength: 2_000 },
                    { type: "boolean" },
                    { type: "integer" },
                    { type: "number" },
                  ],
                },
              },
              confirm: {
                const: true,
              },
            },
            required: %w[reviewable_id action_id confirm],
          ),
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
        input_schema:
          object_schema(
            {
              categories: {
                type: "array",
                items: {
                  type: "string",
                  minLength: 1,
                  maxLength: 200,
                },
                maxItems: 50,
              },
              plugin: {
                type: "string",
                minLength: 1,
                maxLength: 200,
              },
              names: {
                type: "array",
                items: {
                  type: "string",
                  pattern: "^[a-z0-9_]+$",
                  maxLength: 200,
                },
                maxItems: 100,
              },
              overridden_only: {
                type: "boolean",
              },
              offset: {
                type: "integer",
                minimum: 0,
                default: 0,
              },
              limit: {
                type: "integer",
                minimum: 1,
                maximum: 500,
                default: 100,
              },
            },
          ),
        annotations: READ_ONLY,
        risk: :administration,
        default_enabled: true,
      )
      setting_value_schema = {
        oneOf: [
          { type: "string", maxLength: 20_000 },
          { type: "number" },
          { type: "boolean" },
          {
            type: "array",
            items: {
              oneOf: [{ type: "string", maxLength: 2_000 }, { type: "number" }],
            },
            maxItems: 200,
          },
        ],
      }
      register_tool(
        registry,
        "discourse_update_site_setting",
        title: "Update site setting",
        description:
          "Sets or resets one ordinary site setting after a current-value check and explicit confirmation.",
        implementation: Tools::UpdateSiteSetting,
        input_schema:
          object_schema(
            {
              setting: {
                type: "string",
                pattern: "^[a-z0-9_]+$",
                maxLength: 200,
              },
              operation: {
                type: "string",
                enum: %w[set reset_to_default],
              },
              value: setting_value_schema,
              expected_current_value: setting_value_schema,
              confirm_change: {
                const: true,
              },
              confirm_required_setting: {
                const: true,
              },
            },
            required: %w[setting operation expected_current_value confirm_change],
          ),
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
        input_schema:
          object_schema(
            {
              theme_id: {
                type: "integer",
              },
              expected_code_revision: {
                type: "string",
                pattern: "^[0-9a-f]{64}$",
              },
              css: {
                type: "string",
                maxLength: 65_536,
              },
              javascript: {
                type: "string",
                maxLength: 65_536,
              },
            },
            required: %w[theme_id expected_code_revision],
          ),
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
        input_schema: object_schema({ theme_id: { type: "integer" } }, required: %w[theme_id]),
        annotations: READ_ONLY,
        risk: :administration,
        default_enabled: true,
      )

      theme_field_schema = {
        type: "object",
        properties: {
          name: {
            type: "string",
            minLength: 1,
            maxLength: 255,
          },
          target: {
            type: "string",
            enum: Tools::ThemeSupport::TARGETS,
          },
          value: {
            type: "string",
            maxLength: 1_000_000,
            description:
              "Inline source code or text for this field. Put CSS, SCSS, JavaScript, HTML, and YAML source here. An empty string removes an existing inline field.",
          },
          type: {
            type: "string",
            enum: Tools::ThemeSupport::FIELD_TYPES,
          },
          type_id: {
            type: "integer",
            minimum: 0,
            description:
              "Advanced numeric field type. Prefer type or allow inference from name and target.",
          },
          upload_id: {
            type: "integer",
            minimum: 1,
            description:
              "An existing upload ID returned by an upload tool. Only valid with type theme_upload_var or theme_screenshot_upload_var. Omit value when supplying upload_id. For inline source code, use value and omit upload_id.",
          },
        },
        required: %w[name target],
        additionalProperties: false,
      }
      register_tool(
        registry,
        "discourse_create_theme",
        title: "Create theme",
        description:
          "Creates theme metadata or a component. For additive styling use component:true, then attach with update_theme parent_theme_ids; enabled alone does not apply it. Standalone themes do not affect the default theme unless made default or selected by a user. For inline CSS/JavaScript prefer creating without fields, then discourse_set_theme_code using the returned code_revision. theme_fields is an advanced file/asset interface; do not invent upload IDs.",
        implementation: Tools::CreateTheme,
        input_schema:
          object_schema(
            {
              name: {
                type: "string",
                minLength: 1,
                maxLength: 100,
              },
              user_selectable: {
                type: "boolean",
                default: false,
              },
              color_scheme_id: {
                type: "integer",
                minimum: 1,
              },
              component: {
                type: "boolean",
                default: false,
              },
              default: {
                type: "boolean",
                default: false,
              },
              theme_fields: {
                type: "array",
                items: theme_field_schema,
                maxItems: 100,
              },
            },
            required: %w[name],
          ),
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
        input_schema:
          object_schema(
            {
              theme_id: {
                type: "integer",
              },
              name: {
                type: "string",
                minLength: 1,
                maxLength: 100,
              },
              color_scheme_id: {
                type: "integer",
                minimum: 1,
              },
              dark_color_scheme_id: {
                type: "integer",
                minimum: 1,
              },
              user_selectable: {
                type: "boolean",
              },
              component: {
                type: "boolean",
                description:
                  "Convert in place between theme and component. The default theme cannot be converted.",
              },
              enabled: {
                type: "boolean",
              },
              auto_update: {
                type: "boolean",
              },
              default: {
                type: "boolean",
              },
              theme_fields: {
                type: "array",
                items: theme_field_schema,
                maxItems: 100,
              },
              child_theme_ids: {
                type: "array",
                items: {
                  type: "integer",
                  minimum: 1,
                },
                maxItems: 50,
              },
              parent_theme_ids: {
                type: "array",
                items: {
                  type: "integer",
                },
                maxItems: 50,
              },
            },
            required: %w[theme_id],
          ),
        annotations: WRITE,
        risk: :administration,
        default_enabled: true,
      )
    end

    def register_theme_management_tools(registry)
      theme_id = { type: "integer", minimum: 1 }
      name = { type: "string", minLength: 1, maxLength: 255 }
      filename = name.merge(not: { pattern: '[/\\\\\u0000\r\n]' })
      confirmation = { type: "boolean" }
      encoded_file = {
        type: "string",
        minLength: 1,
        maxLength: Tools::ThemeManagementSupport::MAX_ENCODED_BYTES,
      }

      register_tool(
        registry,
        "discourse_list_themes",
        title: "List themes",
        description: "Lists installed themes and components. Requires administrator access.",
        implementation: Tools::ListThemes,
        input_schema:
          object_schema(
            {
              limit: {
                type: "integer",
                minimum: 1,
                maximum: 100,
              },
              offset: {
                type: "integer",
                minimum: 0,
              },
            },
          ),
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
        input_schema:
          object_schema(
            { theme_id:, expected_name: name, confirm: confirmation },
            required: %w[theme_id expected_name confirm],
          ),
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
        input_schema:
          object_schema(
            {
              remote_url: {
                type: "string",
                minLength: 1,
                maxLength: 10_000,
              },
              branch: name,
              archive_data: encoded_file,
              filename: filename,
              replace_theme_id: theme_id,
              expected_name: name,
              confirm_replace: confirmation,
              confirm_external_code: confirmation,
              run_migrations: confirmation,
              confirm_run_migrations: confirmation,
              components: {
                type: "string",
                enum: %w[none merge sync],
              },
            },
            required: %w[confirm_external_code],
          ),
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
        input_schema:
          object_schema(
            {
              theme_id:,
              action: {
                type: "string",
                enum: %w[check update],
              },
              expected_remote_url: {
                type: "string",
                minLength: 1,
                maxLength: 10_000,
              },
              confirm_external_code: confirmation,
              confirm_run_migrations: confirmation,
            },
            required: %w[theme_id action],
          ),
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
        input_schema:
          object_schema({ filename:, file_data: encoded_file }, required: %w[filename file_data]),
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
        input_schema:
          object_schema(
            {
              theme_id: {
                type: "integer",
              },
              name:,
              operation: {
                type: "string",
                enum: %w[set revert],
              },
              value: {
                anyOf: [
                  { type: "string", maxLength: 500_000 },
                  { type: "number" },
                  { type: "boolean" },
                  { type: "array", maxItems: 100, items: { type: "object", maxProperties: 100 } },
                ],
              },
              confirm: confirmation,
            },
            required: %w[theme_id name operation],
          ),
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
        input_schema:
          object_schema(
            {
              theme_id: {
                type: "integer",
              },
              expected_name: name,
              locale: {
                type: "string",
                minLength: 1,
                maxLength: 20,
              },
              translations: {
                type: "object",
                minProperties: 1,
                maxProperties: 100,
                propertyNames: {
                  maxLength: 255,
                },
                additionalProperties: {
                  type: "string",
                  maxLength: 10_000,
                },
              },
            },
            required: %w[theme_id expected_name locale translations],
          ),
        annotations: WRITE,
        risk: :administration,
        default_enabled: true,
      )
    end

    def register_group_tools(registry)
      group_name = { type: "string", minLength: 1, maxLength: 100 }
      pagination = {
        limit: {
          type: "integer",
          minimum: 1,
          maximum: 100,
        },
        offset: {
          type: "integer",
          minimum: 0,
        },
      }
      register_tool(
        registry,
        "discourse_list_groups",
        title: "List groups",
        description: "Lists groups visible to the authenticated user.",
        implementation: Tools::ListGroups,
        input_schema:
          object_schema(
            {
              page: {
                type: "integer",
                minimum: 0,
              },
              limit: pagination[:limit],
              order: {
                type: "string",
                enum: %w[name user_count],
              },
              ascending: {
                type: "boolean",
              },
              filter: {
                type: "string",
                minLength: 1,
                maxLength: 100,
              },
              username: {
                type: "string",
                minLength: 1,
                maxLength: 60,
              },
              type: {
                type: "string",
                enum: %w[my owner public close automatic non_automatic],
              },
            },
          ),
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_get_group",
        title: "Get group",
        description: "Gets safe details and caller capabilities for one visible group.",
        implementation: Tools::GetGroup,
        input_schema: object_schema({ id: { type: "integer", minimum: 1 }, name: group_name }),
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_list_group_members",
        title: "List group members",
        description: "Lists members and owners when the authenticated user may see them.",
        implementation: Tools::ListGroupMembers,
        input_schema:
          object_schema(
            {
              name: group_name,
              **pagination,
              filter: {
                type: "string",
                minLength: 1,
                maxLength: 100,
              },
              order: {
                type: "string",
                enum: %w[username last_posted_at last_seen_at added_at],
              },
              ascending: {
                type: "boolean",
              },
            },
            required: %w[name],
          ),
        annotations: READ_ONLY,
        default_enabled: true,
      )
      register_tool(
        registry,
        "discourse_list_group_membership_requests",
        title: "List group membership requests",
        description: "Lists pending requests for a group the authenticated user may manage.",
        implementation: Tools::ListGroupMembershipRequests,
        input_schema:
          object_schema(
            {
              name: group_name,
              **pagination,
              filter: {
                type: "string",
                minLength: 1,
                maxLength: 100,
              },
              ascending: {
                type: "boolean",
              },
            },
            required: %w[name],
          ),
        annotations: READ_ONLY,
        default_enabled: true,
      )
      group_id = { type: "integer", minimum: 1 }
      user_selectors = {
        usernames: {
          type: "array",
          items: {
            type: "string",
            minLength: 1,
            maxLength: 60,
          },
          minItems: 1,
          maxItems: Tools::ManageGroupMembers::MAX_SELECTED_USERS,
        },
        user_ids: {
          type: "array",
          items: {
            type: "integer",
            minimum: 1,
          },
          minItems: 1,
          maxItems: Tools::ManageGroupMembers::MAX_SELECTED_USERS,
        },
        user_emails: {
          type: "array",
          items: {
            type: "string",
            format: "email",
            minLength: 3,
            maxLength: 513,
          },
          minItems: 1,
          maxItems: Tools::ManageGroupMembers::MAX_SELECTED_USERS,
        },
      }
      group_settings = {
        full_name: {
          type: %w[string null],
          maxLength: Tools::CreateGroup::MAX_NAME_LENGTH,
        },
        title: {
          type: %w[string null],
          maxLength: Tools::CreateGroup::MAX_NAME_LENGTH,
        },
        bio_raw: {
          type: %w[string null],
          maxLength: Tools::CreateGroup::MAX_BIO_LENGTH,
        },
        visibility_level: {
          type: "integer",
          enum: Tools::CreateGroup::VISIBILITY_LEVELS,
        },
        members_visibility_level: {
          type: "integer",
          enum: Tools::CreateGroup::VISIBILITY_LEVELS,
        },
        mentionable_level: {
          type: "integer",
          enum: Tools::CreateGroup::ALIAS_LEVELS,
        },
        messageable_level: {
          type: "integer",
          enum: Tools::CreateGroup::ALIAS_LEVELS,
        },
        default_notification_level: {
          type: "integer",
          enum: Tools::CreateGroup::NOTIFICATION_LEVELS,
        },
        public_admission: {
          type: "boolean",
        },
        public_exit: {
          type: "boolean",
        },
        allow_membership_requests: {
          type: "boolean",
        },
        membership_request_template: {
          type: %w[string null],
          maxLength: Tools::CreateGroup::MAX_TEMPLATE_LENGTH,
        },
        primary_group: {
          type: "boolean",
        },
        publish_read_state: {
          type: "boolean",
        },
        grant_trust_level: {
          type: %w[integer null],
          minimum: 0,
          maximum: 4,
        },
        automatic_membership_email_domains: {
          type: %w[string null],
          maxLength: 1_000,
        },
        flair_icon: {
          type: %w[string null],
          maxLength: 100,
        },
        flair_bg_color: {
          type: %w[string null],
          maxLength: 20,
        },
        flair_color: {
          type: %w[string null],
          maxLength: 20,
        },
      }
      notification_defaults =
        GroupUpdater::NOTIFICATION_DEFAULT_LEVELS.each_with_object({}) do |level, schema|
          schema[:"#{level}_category_ids"] = {
            type: "array",
            items: {
              type: "integer",
              minimum: 1,
            },
            maxItems: 100,
          }
          schema[:"#{level}_tags"] = {
            type: "array",
            items: {
              type: "string",
              minLength: 1,
              maxLength: 100,
            },
            maxItems: 100,
          }
        end

      register_tool(
        registry,
        "discourse_create_group",
        title: "Create group",
        description: "Creates a group and returns its ID and name. Requires group creation rights.",
        implementation: Tools::CreateGroup,
        input_schema:
          object_schema(
            {
              name: {
                type: "string",
                minLength: 1,
                maxLength: Tools::CreateGroup::MAX_NAME_LENGTH,
              },
              **group_settings,
              owner_usernames: {
                type: "array",
                items: {
                  type: "string",
                  minLength: 1,
                  maxLength: 60,
                },
                maxItems: Tools::CreateGroup::MAX_INITIAL_USERNAMES,
              },
              usernames: {
                type: "array",
                items: {
                  type: "string",
                  minLength: 1,
                  maxLength: 60,
                },
                maxItems: Tools::CreateGroup::MAX_INITIAL_USERNAMES,
              },
            },
            required: %w[name],
          ),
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
        input_schema:
          object_schema(
            {
              group_id:,
              name: {
                type: "string",
                minLength: 1,
                maxLength: Tools::UpdateGroup::MAX_NAME_LENGTH,
              },
              **group_settings,
              **notification_defaults,
              update_existing_users: {
                type: "boolean",
              },
            },
            required: %w[group_id],
          ),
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
        input_schema:
          object_schema(
            {
              group_id:,
              expected_name: {
                type: "string",
                minLength: 1,
                maxLength: Tools::UpdateGroup::MAX_NAME_LENGTH,
              },
              confirm: {
                type: "boolean",
              },
            },
            required: %w[group_id expected_name confirm],
          ),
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
        input_schema:
          object_schema(
            {
              group_id:,
              action: {
                type: "string",
                enum: Tools::ManageGroupMembers::ACTIONS,
              },
              **user_selectors,
              notify_users: {
                type: "boolean",
              },
            },
            required: %w[group_id action],
          ),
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
        input_schema:
          object_schema(
            {
              group_id:,
              emails: {
                type: "array",
                items: {
                  type: "string",
                  format: "email",
                  minLength: 3,
                  maxLength: 513,
                },
                minItems: 1,
                maxItems: Tools::InviteGroupMembers::MAX_EMAILS,
              },
              skip_email: {
                type: "boolean",
              },
            },
            required: %w[group_id emails],
          ),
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
        input_schema:
          object_schema(
            {
              group_id:,
              action: {
                type: "string",
                enum: Tools::ManageGroupOwners::ACTIONS,
              },
              **user_selectors,
              notify_users: {
                type: "boolean",
              },
            },
            required: %w[group_id action],
          ),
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
        input_schema:
          object_schema(
            {
              group_id:,
              action: {
                type: "string",
                enum: Tools::ManageGroupMembership::ACTIONS,
              },
              reason: {
                type: "string",
                minLength: 1,
                maxLength: Tools::ManageGroupMembership::MAX_REASON_LENGTH,
              },
            },
            required: %w[group_id action],
          ),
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
        input_schema:
          object_schema(
            {
              group_id:,
              username: {
                type: "string",
                minLength: 1,
                maxLength: 60,
              },
              action: {
                type: "string",
                enum: Tools::HandleGroupMembershipRequest::ACTIONS,
              },
            },
            required: %w[group_id username action],
          ),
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
        input_schema:
          object_schema(
            {
              name: group_name,
              before_post_id: {
                type: "integer",
                minimum: 1,
              },
              before: {
                type: "string",
                format: "date-time",
              },
              category_id: {
                type: "integer",
                minimum: 1,
              },
              limit: {
                type: "integer",
                minimum: 1,
                maximum: 20,
              },
            },
            required: %w[name],
          ),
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
        input_schema:
          object_schema(
            {
              query: {
                type: "string",
                enum: Tools::ListUsers::QUERIES,
                default: "active",
              },
              filter: {
                type: "string",
                minLength: 1,
                maxLength: 500,
              },
              order: {
                type: "string",
                enum: Tools::ListUsers::ORDERS,
              },
              ascending: {
                type: "boolean",
                default: false,
              },
              include_emails: {
                type: "boolean",
                default: false,
              },
              page: {
                type: "integer",
                minimum: 0,
                default: 0,
              },
              limit: {
                type: "integer",
                minimum: 1,
                maximum: 100,
                default: 100,
              },
            },
          ),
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
        input_schema:
          object_schema(
            {
              username: {
                type: "string",
                minLength: 1,
                maxLength: 60,
              },
              email: {
                type: "string",
                format: "email",
                maxLength: 508,
              },
              name: {
                type: "string",
                minLength: 1,
                maxLength: 255,
              },
              password: {
                type: "string",
                minLength: 1,
                maxLength: 200,
              },
              invite_code: {
                type: "string",
                maxLength: 1000,
              },
              user_fields: {
                type: "object",
                additionalProperties: false,
                patternProperties: {
                  "^[1-9][0-9]*$" => {
                    oneOf: [
                      { type: "string", maxLength: 2048 },
                      { type: "array", maxItems: 2048, items: { type: "string", maxLength: 2048 } },
                    ],
                  },
                },
              },
              active: {
                type: "boolean",
                default: true,
              },
              approved: {
                type: "boolean",
                default: true,
              },
              upload_id: {
                type: "integer",
                minimum: 1,
              },
            },
            required: %w[username email name password],
          ),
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
        input_schema:
          object_schema(
            {
              username: {
                type: "string",
                minLength: 1,
                maxLength: 60,
              },
              action: {
                type: "string",
                enum: Tools::ManageUserActivation::ACTIONS,
              },
              confirm: {
                const: true,
              },
            },
            required: %w[username action confirm],
          ),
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
            { uri: { type: "string", pattern: "^discourse://topic/[0-9]+$" } },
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
            { uri: { type: "string", pattern: "^discourse://post/[0-9]+$" } },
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
            { question: { type: "string", minLength: 1, maxLength: 1000 } },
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
              topic_id: {
                type: "integer",
                minimum: 1,
              },
              instructions: {
                type: "string",
                maxLength: 1000,
              },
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
