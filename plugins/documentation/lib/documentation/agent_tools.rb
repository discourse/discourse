# frozen_string_literal: true

module Documentation
  # Agent tools that run the same operations as the documentation index MCP tools,
  # under the MCP tools' names and input schemas. Loaded only with Discourse AI.
  module AgentTools
    class ReadDocumentationIndex < DiscourseAi::Agents::Tools::McpTool
      include DiscourseAi::Agents::Tools::ForumRead

      MCP_IDENTIFIER = "discourse_documentation_index_read"

      def self.signature
        {
          name: name,
          description:
            "Reads the documentation sidebar of a category by its ID: sections and links to topics. A large sidebar comes back as an ordered page of entries; if the result has a next_offset, pass it as offset to read on.",
          json_schema: mcp_json_schema,
        }
      end

      def self.accepted_options
        [option(:read_private, type: :boolean, default: false)]
      end

      def self.available_for_context?(_context)
        mcp_tool.available?
      end

      def invoke
        arguments = mcp_arguments
        guardian = forum_guardian
        result = mcp_operation.read!(arguments, guardian:, fits: method(:fits?))
        record_forum_reads(guardian, category_ids: [arguments["category_id"]])
        result[:structuredContent]
      rescue DiscourseMcp::ToolError => e
        error_response(e.message)
      end

      protected

      def description_args
        { category_id: parameters[:category_id] }
      end

      private

      # the same budget Read uses for topic content
      def fits?(result)
        budget = [(llm.max_prompt_tokens * 0.3).to_i, 20_000].min
        llm.tokenizer.size(result[:structuredContent].to_json) <= budget
      end
    end

    class ListUnindexedDocumentationTopics < DiscourseAi::Agents::Tools::McpTool
      MCP_IDENTIFIER = "discourse_documentation_index_list_unindexed_topics"

      def self.signature
        {
          name: name,
          description:
            "Lists the topics in a category, by its ID, that are missing from the category's saved documentation sidebar. Admin only. Page with page, starting at 0.",
          json_schema: mcp_json_schema,
        }
      end

      # titles from categories only the admin can see must not reach other readers
      def self.available_for_context?(context)
        !!context&.user&.admin? && mcp_tool.available? &&
          DiscourseAi::Agents::McpAppSetup.private_conversation?(context)
      end

      def invoke
        if !DiscourseAi::Agents::McpAppSetup.private_conversation?(context)
          return(
            error_response(
              I18n.t("documentation.errors.unindexed_topics_private_conversation_required"),
            )
          )
        end

        # only the requester can authorize this, never the bot's own account
        mcp_operation.list!(mcp_arguments, guardian: Guardian.new(context.user))
      rescue DiscourseMcp::ToolError => e
        error_response(e.message)
      end

      protected

      def description_args
        { category_id: parameters[:category_id] }
      end
    end

    class EditDocumentationIndex < DiscourseAi::Agents::Tools::McpWriteTool
      MCP_IDENTIFIER = "discourse_documentation_index_patch"

      def self.signature
        {
          name: name,
          description:
            "Applies one change to a category's documentation sidebar (add_section, move_section, add_topic_links, remove_section, or remove_topic_link). Needs an administrator's approval. Use IDs from discourse_documentation_index_read. Administrators only.",
          json_schema: mcp_json_schema.except("oneOf", "dependentRequired"),
        }
      end

      def self.arguments_schema
        mcp_json_schema
      end

      def self.authorized_guardian?(guardian)
        guardian.is_admin?
      end

      def self.reviewable_by_moderator?
        false
      end

      def description_args
        { category_id: parameters[:category_id], operation: parameters[:operation] }
      end

      private

      def check(arguments, guardian)
        category = Category.find_by(id: arguments["category_id"])
        if category.blank? || !guardian.can_see?(category)
          return error_response(I18n.t("mcp_tools.errors.category_not_found"))
        end
        if category.documentation_index&.mode_topic?
          return error_response(I18n.t("documentation.errors.index_topic_managed"))
        end

        nil
      end

      def perform(arguments, guardian)
        mcp_operation.patch!(arguments, guardian:, fits: method(:fits?))[:structuredContent]
      end

      def fits?(result)
        return false if llm.nil? || !DiscourseAi::Agents::McpAppSetup.private_conversation?(context)

        budget = [(llm.max_prompt_tokens * 0.3).to_i, 20_000].min
        llm.tokenizer.size(result[:structuredContent].to_json) <= budget
      end

      def not_allowed_message
        I18n.t("documentation.errors.index_admin_required")
      end

      def unavailable_message
        I18n.t("documentation.errors.index_editor_unavailable")
      end
    end
  end
end
