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
              "List the AI agents and apps connected to this site's MCP server and the tools they called recently, newest first. Read-only. Use it to answer what an external AI agent did on this site.",
            parameters: [
              {
                name: "days",
                description: "How many days of activity to include (1-#{MAX_DAYS}).",
                type: "integer",
              },
            ],
          }
        end

        def invoke
          unless context&.user&.admin? && guardian.is_admin?
            return(
              error_response(I18n.t("discourse_ai.ai_bot.list_mcp_activity.errors.not_allowed"))
            )
          end

          tool_calls = tool_calls_in_range
          recent = tool_calls.preload(:user, :client).order(id: :desc).limit(MAX_ACTIVITY + 1).to_a
          has_more_activity = recent.length > MAX_ACTIVITY
          recent.pop if has_more_activity

          {
            mcp_server_enabled: SiteSetting.mcp_server_enabled,
            days: days,
            url: "#{Discourse.base_url}/admin/config/mcp/activity",
            **connections,
            tool_calls: tool_calls.sum(:occurrences),
            failed_tool_calls: tool_calls.where(outcome: "error").sum(:occurrences),
            rate_limited_requests:
              McpAuditLog.where(occurred_at: range, outcome: "rate_limited").sum(:occurrences),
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

        def range
          (days - 1).days.ago.beginning_of_day..::Time.zone.now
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
            app: app_name(entry.client),
            username: entry.user&.username,
            tool: DiscourseMcp.registry.find(:tool, entry.tool) ? entry.tool : UNKNOWN_TOOL,
            outcome: entry.outcome == "success" ? "completed" : "failed",
            occurrences: entry.occurrences,
          }
        end

        # Grants stay in the database after access is removed, so report what the
        # admin authorizations page reports: whether the app can still connect.
        def connections
          grants = McpOauthAuthorization.where(revoked_at: nil).where.not(status: "revoked")
          total = grants.count
          listed =
            grants
              .includes(:client, :user, :scope_records)
              .order(consented_at: :desc)
              .limit(MAX_CONNECTIONS)
              .to_a
          statuses = DiscourseMcp::AuthorizationStatus.for(listed)

          {
            connections:
              listed.map do |authorization|
                {
                  app: app_name(authorization.client),
                  username: authorization.user.username,
                  connected_at: authorization.consented_at,
                  status: statuses.fetch(authorization.id),
                }
              end,
            total_connections: total,
            has_more_connections: total > listed.length,
          }
        end

        def app_name(client)
          client&.name&.truncate(MAX_APP_NAME_LENGTH)
        end
      end
    end
  end
end
