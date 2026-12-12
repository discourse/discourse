# frozen_string_literal: true

module Documentation
  module AiAgentTools
    class ReadDocumentationIndex < DiscourseAi::Agents::Tools::ForumReadTool
      def self.available?
        SiteSetting.documentation_enabled && UpcomingChanges.enabled?(:documentation_index_editor)
      end

      def self.name
        "discourse_read_documentation_index"
      end

      def self.translation_key
        "read_documentation_index"
      end

      def self.signature
        signature_from_schema(
          description: "Read a page of a category’s documentation sidebar.",
          input_schema: Documentation::McpTools::ReadIndex::INPUT_SCHEMA,
        )
      end

      def invoke
        guardian = read_guardian(require_private_conversation: true)
        raise Discourse::InvalidAccess unless self.class.available?

        args = schema_arguments!
        category = Category.find_by(id: args.fetch("category_id"))
        sections = Index.sections_for(category, guardian:)
        entries = Index.flatten_sidebar_sections(sections)
        offset = args.fetch("offset", 0)
        rows = offset < entries.size ? entries.slice(offset, Index::ENTRY_PAGE_SIZE) : []
        loop do
          next_offset = offset + rows.length
          result =
            bounded_read_result(
              { entries: rows, next_offset: (next_offset if next_offset < entries.length) },
              retry_message: I18n.t("mcp_tools.errors.index_entry_too_large"),
            )
          return result if result.key?(:entries) || rows.length <= 1

          rows = rows.first(rows.length / 2)
        end
      rescue Discourse::NotFound
        error_response(I18n.t("mcp_tools.errors.category_not_found"))
      rescue Discourse::InvalidAccess
        error_response(I18n.t("invalid_access"))
      rescue Discourse::InvalidParameters
        error_response(
          I18n.t("discourse_ai.ai_bot.community_tools.invalid_documentation_arguments"),
        )
      end
    end

    class ListUnindexedDocumentationTopics < DiscourseAi::Agents::Tools::RequesterOwnedReadTool
      def self.available?
        UpcomingChanges.enabled?(:documentation_index_editor)
      end

      def self.name
        "discourse_list_unindexed_documentation_topics"
      end

      def self.translation_key
        "list_unindexed_documentation_topics"
      end

      def self.signature
        signature_from_schema(
          description: "List eligible category topics missing from the saved documentation index.",
          input_schema: Documentation::McpTools::ListUnindexedTopics::INPUT_SCHEMA,
        )
      end

      def invoke
        guardian = requester_guardian!
        unless self.class.available?
          return error_response(I18n.t("documentation.errors.index_editor_unavailable"))
        end

        result =
          UnindexedTopicsList.call(
            params: schema_arguments!,
            options: {
              exclude_saved_index: true,
            },
            guardian:,
          )
        unless result.success?
          return error_response(I18n.t("documentation.errors.unindexed_topics_unavailable"))
        end

        topics =
          ActiveModel::ArraySerializer.new(
            result.topics,
            each_serializer: UnindexedTopicSerializer,
            root: false,
          ).as_json
        bounded_read_result(
          {
            topics:,
            total_count: result.total_count,
            page: result.params.page.to_i,
            per_page: UnindexedTopicsList::PAGE_SIZE,
          },
          retry_message: I18n.t("discourse_ai.ai_bot.community_tools.result_too_large"),
        )
      rescue Discourse::InvalidAccess
        private_read_error
      rescue Discourse::InvalidParameters
        error_response(
          I18n.t("discourse_ai.ai_bot.community_tools.invalid_documentation_arguments"),
        )
      end
    end

    class EditDocumentationIndex < DiscourseAi::Agents::Tools::RequesterOwnedWriteTool
      def self.available?
        UpcomingChanges.enabled?(:documentation_index_editor)
      end

      def self.name
        "discourse_edit_documentation_index"
      end

      def self.translation_key
        "edit_documentation_index"
      end

      def self.mandatory_approval?
        true
      end

      def self.argument_schema
        Documentation::McpTools::PatchIndex::INPUT_SCHEMA
      end

      def self.signature
        signature_from_schema(
          description: "Apply one approved change to a category’s documentation sidebar.",
          input_schema: argument_schema.except(:oneOf, :dependentRequired),
        )
      end

      def validation_error
        error = super
        return error if error

        requester_guardian!.ensure_is_admin!
        unless self.class.available?
          return error_response(I18n.t("documentation.errors.index_editor_unavailable"))
        end

        schema_arguments!
        nil
      rescue Discourse::InvalidAccess
        error_response(I18n.t("documentation.errors.index_admin_required"))
      rescue Discourse::InvalidParameters
        error_response(
          I18n.t("discourse_ai.ai_bot.community_tools.invalid_documentation_arguments"),
        )
      end

      def invoke
        guardian = requester_guardian!
        unless self.class.available?
          return error_response(I18n.t("documentation.errors.index_editor_unavailable"))
        end

        params = schema_arguments!
        result = IndexPatcher.call(params:, guardian:)
        unless result.success?
          return error_response(I18n.t("documentation.errors.index_patch_failed"))
        end

        { applied: true, category_id: result.category.id, read_offset: 0 }
      rescue RequesterConversationRequired
        private_write_error
      rescue Discourse::InvalidAccess
        error_response(I18n.t("documentation.errors.index_admin_required"))
      rescue Discourse::InvalidParameters
        error_response(
          I18n.t("discourse_ai.ai_bot.community_tools.invalid_documentation_arguments"),
        )
      end
    end
  end
end
