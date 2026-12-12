# frozen_string_literal: true

module ::Documentation
  module Initializers
    class RegisterMcpTools < Initializer
      def apply
        plugin.register_mcp_tool(
          "discourse_read_documentation_index",
          legacy_identifier: "discourse_documentation_index_read",
          title: "Read documentation index",
          description: <<~TEXT.squish,
            Reads the documentation sidebar for a category. Large indexes are returned as an
            ordered page of sections and links. If the result includes a next_offset, pass it
            as offset to continue.
          TEXT
          implementation: Documentation::McpTools::ReadIndex,
          input_schema: Documentation::McpTools::ReadIndex::INPUT_SCHEMA,
          output_schema: Documentation::McpTools::ReadIndex::OUTPUT_SCHEMA,
          required_scopes: Documentation::McpTools::ReadIndex::REQUIRED_SCOPES,
          annotations: {
            readOnlyHint: true,
            destructiveHint: false,
          },
          risk: :read,
          availability: -> { UpcomingChanges.enabled?(:documentation_index_editor) },
        )

        plugin.register_mcp_tool(
          "discourse_list_unindexed_documentation_topics",
          legacy_identifier: "discourse_documentation_index_list_unindexed_topics",
          title: "List unindexed documentation topics",
          description: <<~TEXT.squish,
            Lists category topics that are missing from the saved documentation sidebar.
            Requires a site admin. Results are paginated starting at page 0.
          TEXT
          implementation: Documentation::McpTools::ListUnindexedTopics,
          input_schema: Documentation::McpTools::ListUnindexedTopics::INPUT_SCHEMA,
          output_schema: Documentation::McpTools::ListUnindexedTopics::OUTPUT_SCHEMA,
          required_scopes: Documentation::McpTools::ListUnindexedTopics::REQUIRED_SCOPES,
          annotations: {
            readOnlyHint: true,
            destructiveHint: false,
          },
          risk: :read,
          availability: -> { UpcomingChanges.enabled?(:documentation_index_editor) },
        )

        plugin.register_mcp_tool(
          "discourse_edit_documentation_index",
          legacy_identifier: "discourse_documentation_index_patch",
          title: "Edit documentation index",
          description: <<~TEXT.squish,
            Applies one change to a category's documentation sidebar. Add a section with optional
            topic links, move a section with its contents, append topic links, remove a section
            with its contents, or remove a topic link from a section. Use IDs from the read index
            tool. Adding a section without placement appends it at the top level.
            If the result includes a read_offset, use the read index tool with that offset
            to fetch the updated sidebar.
          TEXT
          implementation: Documentation::McpTools::PatchIndex,
          input_schema: Documentation::McpTools::PatchIndex::INPUT_SCHEMA,
          output_schema: Documentation::McpTools::PatchIndex::OUTPUT_SCHEMA,
          required_scopes: Documentation::McpTools::PatchIndex::REQUIRED_SCOPES,
          annotations: {
            readOnlyHint: false,
            destructiveHint: true,
          },
          risk: :destructive,
          availability: -> { UpcomingChanges.enabled?(:documentation_index_editor) },
        )

        if defined?(DiscourseAi)
          require_relative "../ai_agent_tools"
          index_tools = [
            Documentation::AiAgentTools::ReadDocumentationIndex,
            Documentation::AiAgentTools::ListUnindexedDocumentationTopics,
            Documentation::AiAgentTools::EditDocumentationIndex,
          ]
          DiscourseAi.register_tools(index_tools, plugin:)
          plugin.register_modifier(:ai_agent_available_tools) do |tools|
            tools.reject { |tool| index_tools.include?(tool) && !tool.available? }
          end
        end
      end
    end
  end
end
