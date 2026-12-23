# frozen_string_literal: true

module DiscourseDataExplorer
  # Agent tools that run the same operations as the Data Explorer MCP tools,
  # under the MCP tools' names and input schemas.
  module AgentTools
    class Base < DiscourseAi::Agents::Tools::McpTool
      def self.help
        I18n.t("discourse_data_explorer.agent_tools.#{name}.help")
      end

      def self.available_for_context?(context)
        !!context&.user&.admin? && mcp_tool.available?
      end

      def help
        self.class.help
      end

      def summary
        I18n.t("discourse_data_explorer.agent_tools.#{name}.summary")
      end

      def details
        summary
      end

      def invoke
        # a saved call can run after an admin turned Data Explorer off
        if !self.class.mcp_tool.available?
          return error_response(I18n.t("discourse_data_explorer.agent_tools.not_allowed"))
        end

        # only the requester or approver can authorize this, never the bot's own account
        perform(mcp_arguments, Guardian.new(context.user))
      rescue Discourse::InvalidAccess
        error_response(I18n.t("discourse_data_explorer.agent_tools.not_allowed"))
      rescue DiscourseMcp::ToolError => e
        error_response(e.message)
      rescue RateLimiter::LimitExceeded => e
        error_response(e.description)
      rescue ActiveRecord::ActiveRecordError
        error_response(I18n.t("discourse_data_explorer.agent_tools.database_error"))
      end
    end

    # Writes always need a person's approval, in place of MCP's confirm fields.
    class WriteBase < Base
      def self.available_for_context?(context)
        super && authoring_allowed?(context.user, :visibility)
      end

      def self.authoring_allowed?(user, phase)
        authoring_access(user, phase).allowed
      end

      def self.authoring_access(user, phase)
        DiscourseAi::Agents::AdminAssistantAccess.check(
          feature: AdminAssistant::Capability::FEATURE,
          user:,
          phase:,
        )
      end

      def self.requires_approval?
        true
      end

      def self.mandatory_approval?
        true
      end

      # the proposed SQL is admin-only data
      def self.reviewable_by_moderator?
        false
      end

      # runs before the approval request, so a call that can't succeed never reaches a reviewer
      def validation_error
        access_error(:request) || check(mcp_arguments, Guardian.new(context.user))
      rescue Discourse::InvalidAccess
        error_response(I18n.t("discourse_data_explorer.agent_tools.not_allowed"))
      rescue DiscourseMcp::ToolError => e
        error_response(e.message)
      end

      def invoke
        approval_error || access_error(:approval) || super
      end

      def approval_parameters
        parameters.filter_map do |key, value|
          if key.to_s == "group_ids" && context.user&.admin?
            ids = Array(value).map(&:to_i)
            names = Group.where(id: ids).pluck(:id, :name).to_h
            # an ID with no group shows as the ID, and an empty list removes all access
            label = ids.map { |id| names[id] || id.to_s }.join(", ").presence
            {
              label: "groups",
              value: label || I18n.t("discourse_data_explorer.agent_tools.no_groups"),
            }
          else
            { label: key.to_s, value: value.is_a?(String) ? value : JSON.generate(value) }
          end
        end
      end

      private

      def check(arguments, guardian)
        mcp_operation.check!(arguments, guardian:)
        nil
      end

      def access_error(phase)
        not_allowed = I18n.t("discourse_data_explorer.agent_tools.not_allowed")
        return error_response(not_allowed) if !self.class.mcp_tool.available?
        return error_response(not_allowed) if !context.user&.admin?

        access = self.class.authoring_access(context.user, phase)
        error_response(access.message.presence || not_allowed) if !access.allowed
      end

      # Only the reviewable that holds this call can run it, and only while
      # pending. Reviewable#perform locks the row first, so a second approval
      # that waited on the lock sees the first one's result.
      def approval_error
        reviewable = ReviewableAiToolAction.find_by(id: context.reviewable_id)
        tool_names = [self.class.name, self.class::LEGACY_NAME].compact
        if !reviewable&.pending? || tool_names.exclude?(reviewable.target&.tool_name)
          error_response(I18n.t("discourse_data_explorer.agent_tools.approval_required"))
        end
      end

      def query_label(id)
        return if !context.user&.admin?

        name = DiscourseDataExplorer::Query.where(id:, hidden: false).pick(:name)
        { label: "query", value: name } if name
      end
    end

    class GetQuery < Base
      # not on writes: approval runs without the conversation, and the approver sees the SQL
      prepend DiscourseAi::Agents::Tools::PrivateConversationOnly

      MCP_IDENTIFIER = "discourse_get_query"

      def self.signature
        {
          name:,
          description:
            "Returns a saved Data Explorer query: its name, description, SQL, parameters and the groups that can run it. Administrators only.",
          json_schema: mcp_json_schema,
        }
      end

      def perform(arguments, guardian)
        mcp_operation.read!(arguments.fetch("id"), guardian:)
      end
    end

    class RunQuery < Base
      prepend DiscourseAi::Agents::Tools::PrivateConversationOnly

      MCP_IDENTIFIER = "discourse_run_query"
      # a full result can be far larger than the model's context
      MAX_ROWS = 100

      def self.signature
        {
          name:,
          description:
            "Runs a saved Data Explorer query and returns up to #{MAX_ROWS} rows. Pass query parameters in params, keyed by each parameter's identifier.",
          json_schema: mcp_json_schema,
        }
      end

      # members of a query's groups can run it, so this isn't admin only
      def self.available_for_context?(context)
        context&.user.present? && mcp_tool.available?
      end

      def perform(arguments, guardian)
        # JSON allows 5.0 as an integer; "ALL" or no limit means the cap
        limit = arguments["limit"]
        arguments["limit"] = limit.is_a?(Numeric) ? limit.to_i.clamp(1, MAX_ROWS) : MAX_ROWS
        mcp_operation.run!(arguments, guardian:)
      end
    end

    class CreateQuery < WriteBase
      MCP_IDENTIFIER = "discourse_create_query"
      LEGACY_NAME = "create_data_explorer_query"

      def self.signature
        {
          name:,
          description:
            "Saves a new Data Explorer query without running it. Saving needs a person's approval. Group access lets members run the query and read its results. Administrators only.",
          json_schema: mcp_json_schema(without: %w[confirm_save]),
        }
      end

      def validation_error
        legacy_error || super
      end

      def invoke
        legacy_error || super
      end

      def perform(arguments, guardian)
        query = mcp_operation.create!(arguments, guardian:)
        query.merge(status: "success", url: query_url(query[:id]))
      end

      private

      # approvals queued before the fold hold a draft token instead of the query
      def legacy_error
        if parameters.key?(:draft_token)
          error_response(I18n.t("discourse_data_explorer.agent_tools.legacy_request"))
        end
      end

      def query_url(id)
        "#{Discourse.base_url}/admin/plugins/discourse-data-explorer/queries/#{id}"
      end
    end

    class UpdateQuery < WriteBase
      MCP_IDENTIFIER = "discourse_update_query"

      def self.signature
        {
          name:,
          description:
            "Changes the supplied fields of a saved Data Explorer query without running it. An empty group_ids removes group access. Saving needs a person's approval. Administrators only.",
          json_schema: mcp_json_schema(without: %w[confirm_save]),
        }
      end

      def approval_parameters
        [query_label(parameters[:id]), current_sql_label, *super].compact
      end

      def perform(arguments, guardian)
        mcp_operation.update!(arguments, guardian:)
      end

      private

      # lets the approver compare the SQL being replaced with the new SQL
      def current_sql_label
        return if parameters[:sql].blank? || !context.user&.admin?

        sql = DiscourseDataExplorer::Query.where(id: parameters[:id], hidden: false).pick(:sql)
        { label: "current sql", value: sql } if sql
      end
    end

    class DeleteQuery < WriteBase
      MCP_IDENTIFIER = "discourse_delete_query"

      def self.signature
        {
          name:,
          description:
            "Hides a saved Data Explorer query and removes it from the admin dashboard. Needs a person's approval. Administrators only.",
          json_schema: mcp_json_schema(without: %w[confirm_delete]),
        }
      end

      def approval_parameters
        [query_label(parameters[:id]), *super].compact
      end

      def perform(arguments, guardian)
        mcp_operation.delete!(arguments.fetch("id"), guardian:)
      end

      private

      def check(arguments, guardian)
        mcp_operation.check!(arguments.fetch("id"), guardian:)
        nil
      end
    end
  end
end
