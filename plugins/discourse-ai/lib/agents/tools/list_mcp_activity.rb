# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListMcpActivity < Tool
        DEFAULT_DAYS = 30
        MAX_DAYS = 90
        MAX_CONNECTIONS = 20
        MAX_ACTIVITY = 50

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

          report =
            McpActivityReport.new(
              limit: MAX_ACTIVITY,
              start_date: (days - 1).days.ago.to_date.iso8601,
            ).call

          {
            mcp_server_enabled: SiteSetting.mcp_server_enabled,
            days: days,
            url: "#{Discourse.base_url}/admin/config/mcp/activity",
            connections: connections,
            tool_calls: report[:metrics][:tool_calls],
            failed_tool_calls: report[:metrics][:failed_tool_calls],
            activity:
              report[:activity].map do |entry|
                {
                  occurred_at: entry[:occurred_at],
                  app: entry[:client_name],
                  username: entry[:username],
                  tool: entry[:tool],
                  outcome: entry[:outcome],
                  occurrences: entry[:occurrences],
                }
              end,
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

        def connections
          McpOauthAuthorization
            .active
            .includes(:client, :user)
            .order(consented_at: :desc)
            .limit(MAX_CONNECTIONS)
            .map do |authorization|
              {
                app: authorization.client.name,
                username: authorization.user.username,
                connected_at: authorization.consented_at,
              }
            end
        end
      end
    end
  end
end
