# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListMcpActivity < Tool
        DEFAULT_DAYS = 30
        MAX_DAYS = 90
        MAX_CONNECTIONS = 20
        MAX_ACTIVITY = 50
        MAX_APP_NAME_LENGTH = 100
        # Clients choose the tool name they call, so anything this site doesn't
        # offer is reported under this label rather than in the client's words.
        UNKNOWN_TOOL = "unknown_tool"

        def self.name
          "list_mcp_activity"
        end

        def self.signature
          {
            name: name,
            description:
              "List the AI agents and apps you, the requesting administrator, connected to this site's MCP server and the tools they called recently, newest first. Read-only. Other users' agents are not included; for those, link to `url`. `app_id` identifies an app; its name is only a label and may be shared. `rate_limit_events` counts each app and user at most once a minute, not every rejected request. Older activity than `history_retained_days` has been deleted. `grant_status` describes the app's approval as a whole; an app holding a token with fewer scopes may still connect when it reads `access_removed`, so check its recent tool calls before saying it can't connect.",
            parameters: [
              {
                name: "days",
                description: "How many days back from now to include (1-#{MAX_DAYS}).",
                type: "integer",
              },
              {
                name: "app_id",
                description:
                  "Only list tool calls from this app, by the `app_id` from an earlier result.",
                type: "integer",
              },
              {
                name: "tool",
                description:
                  "Only list calls to this MCP tool, for example to find a change among many reads.",
                type: "string",
              },
            ],
          }
        end

        # Results only cover the requesting admin's own agents, so other users'
        # activity never ends up in a reply. Even so, they're only offered to
        # admins in conversations nobody else reads. Bots are trusted only if this site
        # writes their replies: external bots read conversations with their own
        # API keys.
        def self.available_for_context?(context)
          return false if !context&.user&.admin?

          member_ids = FindCategory.conversation_member_ids(context)
          return false if member_ids.nil?

          trusted_ids = [
            context.user.id,
            Discourse::SYSTEM_USER_ID,
            *AiAgent.with_llm_replies.with_user.pluck(:user_id),
            *LlmModel.with_user.pluck(:user_id),
          ]
          (member_ids - trusted_ids).empty?
        end

        def invoke
          unless self.class.available_for_context?(context) && guardian.is_admin?
            return(
              error_response(I18n.t("discourse_ai.ai_bot.list_mcp_activity.errors.not_allowed"))
            )
          end

          tool_calls = for_app(tool_calls_in_range).where(user_id: context.user.id)
          tool_calls = tool_calls.where(tool: tool_filter) if tool_filter
          recent = tool_calls.preload(:user, :client).recent_first.limit(MAX_ACTIVITY + 1).to_a
          has_more_activity = recent.length > MAX_ACTIVITY
          recent.pop if has_more_activity

          {
            mcp_server_enabled: SiteSetting.mcp_server_enabled,
            days: days,
            since: since,
            app_id: app_id,
            tool: tool_filter,
            history_retained_days: SiteSetting.mcp_audit_log_retention_days,
            window_exceeds_history: days > SiteSetting.mcp_audit_log_retention_days,
            url: "#{Discourse.base_url}/admin/config/mcp/activity",
            **connections,
            tool_calls: tool_calls.sum(:occurrences),
            failed_tool_calls: tool_calls.where(outcome: "error").sum(:occurrences),
            # one row per user, client and minute, however many requests were rejected
            rate_limit_events:
              for_app(
                McpAuditLog.where(
                  occurred_at: range,
                  outcome: "rate_limited",
                  user_id: context.user.id,
                ),
              ).count,
            activity: recent.map { |entry| serialize_tool_call(entry) },
            has_more_activity: has_more_activity,
          }
        end

        def description_args
          { count: days }
        end

        private

        def days
          requested = parameters[:days].to_i
          requested.positive? ? [requested, MAX_DAYS].min : DEFAULT_DAYS
        end

        def app_id
          parameters[:app_id].presence&.to_i
        end

        # Filtering before the limit keeps one app's calls reachable on a site
        # where other apps are busier.
        def for_app(relation)
          app_id ? relation.where(mcp_oauth_client_id: app_id) : relation
        end

        def tool_filter
          parameters[:tool].to_s.strip.first(255).presence
        end

        def since
          @since ||= days.days.ago
        end

        def range
          since..
        end

        # Rate-limited requests are counted separately so that a client retrying
        # in a loop can't push the calls it actually made out of the list.
        def tool_calls_in_range
          McpAuditLog
            .where(occurred_at: range, method: "tools/call", outcome: %w[success error])
            .where.not(tool: [nil, ""])
        end

        def serialize_tool_call(entry)
          {
            occurred_at: entry.occurred_at,
            app_id: entry.mcp_oauth_client_id,
            app: app_name(entry.client),
            username: entry.user&.username,
            tool: DiscourseMcp.registry.find(:tool, entry.tool) ? entry.tool : UNKNOWN_TOOL,
            outcome: entry.outcome == "success" ? "completed" : "failed",
            occurrences: entry.occurrences,
          }
        end

        # Grants stay in the database after access is removed, so report what the
        # admin authorizations page reports for the grant. A token refreshed with
        # fewer scopes can still work when the grant reads `access_removed`.
        def connections
          grants =
            McpOauthAuthorization
              .where(user_id: context.user.id, revoked_at: nil)
              .where.not(status: "revoked")
          total = grants.count
          listed =
            grants
              .includes(:client, :user, :scope_records)
              .order(consented_at: :desc)
              .limit(MAX_CONNECTIONS)
              .to_a
          statuses = DiscourseMcp::AuthorizationStatus.for(listed)
          with_credentials = ids_with_credentials(listed.map(&:id))

          {
            connections:
              listed.map do |authorization|
                {
                  app_id: authorization.mcp_oauth_client_id,
                  app: app_name(authorization.client),
                  username: authorization.user.username,
                  # approving an app doesn't mean it ever collected a token
                  authorized_at: authorization.consented_at,
                  has_credentials: with_credentials.include?(authorization.id),
                  grant_status: statuses.fetch(authorization.id),
                }
              end,
            total_connections: total,
            has_more_connections: total > listed.length,
          }
        end

        def ids_with_credentials(authorization_ids)
          now = ::Time.zone.now
          access =
            McpOauthAccessToken.where(
              mcp_oauth_authorization_id: authorization_ids,
              revoked_at: nil,
            ).where("expires_at > ?", now)
          refresh =
            McpOauthRefreshToken.where(
              mcp_oauth_authorization_id: authorization_ids,
              revoked_at: nil,
              consumed_at: nil,
            ).where("expires_at > ?", now)

          (
            access.distinct.pluck(:mcp_oauth_authorization_id) +
              refresh.distinct.pluck(:mcp_oauth_authorization_id)
          ).to_set
        end

        def app_name(client)
          client&.name&.truncate(MAX_APP_NAME_LENGTH)
        end
      end
    end
  end
end
