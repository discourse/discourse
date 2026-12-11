# frozen_string_literal: true

module Documentation
  module McpTools
    class IndexResult
      PAGE_SIZE = Documentation::Index::ENTRY_PAGE_SIZE

      def initialize(category, request_context:)
        @request_context = request_context
        @category = category
        @sections = Documentation::Index.sections_for(category, guardian: request_context.guardian)
      end

      def read(offset:)
        if offset.nil?
          result = full_result
          return result if @request_context.result_fits?(result)
        end

        page(offset || 0)
      end

      def patch
        result = full_result
        return result if @request_context.result_fits?(result)

        DiscourseMcp::ToolHelpers.text_and_structured(
          applied: true,
          category_id: @category.id,
          read_offset: 0,
        )
      end

      private

      def full_result
        DiscourseMcp::ToolHelpers.text_and_structured(sections: @sections)
      end

      def page(offset)
        entries = Documentation::Index.flatten_sidebar_sections(@sections)
        page_entries = offset < entries.size ? entries.slice(offset, PAGE_SIZE) : []
        loop do
          next_offset = offset + page_entries.size
          value = {
            entries: page_entries,
            next_offset: next_offset < entries.size ? next_offset : nil,
          }
          result = DiscourseMcp::ToolHelpers.text_and_structured(value)
          return result if @request_context.result_fits?(result)

          if page_entries.size <= 1
            result[:content] = [{ type: "text", text: I18n.t("mcp_tools.index_page_structured") }]
            return result if @request_context.result_fits?(result)

            raise DiscourseMcp::ToolError, I18n.t("mcp_tools.errors.index_entry_too_large")
          end
          page_entries = page_entries.first(page_entries.size / 2)
        end
      end
    end

    class ReadIndex
      INPUT_SCHEMA = {
        type: "object",
        properties: {
          category_id: {
            type: "integer",
            minimum: 1,
          },
          offset: {
            type: "integer",
            minimum: 0,
            description: "Request an ordered page starting at this entry offset.",
          },
        },
        required: %w[category_id],
        additionalProperties: false,
      }.freeze

      REQUIRED_SCOPES = %w[discourse-doc-categories:read_index].freeze

      LINK_PROPERTIES = {
        text: DiscourseMcp::OutputSchema::STRING,
        href: DiscourseMcp::OutputSchema::STRING,
        topic_id: DiscourseMcp::OutputSchema::INTEGER,
        topic_title: DiscourseMcp::OutputSchema::STRING_OR_NULL,
        custom_title: DiscourseMcp::OutputSchema::BOOLEAN,
      }.freeze
      LINK_OPTIONAL_FIELDS = %w[topic_id topic_title custom_title].freeze
      LINK_SCHEMA =
        DiscourseMcp::OutputSchema.object(optional: LINK_OPTIONAL_FIELDS, **LINK_PROPERTIES)
      LINK_ITEM_SCHEMA =
        DiscourseMcp::OutputSchema.object(
          optional: LINK_OPTIONAL_FIELDS,
          **LINK_PROPERTIES,
          type: {
            const: "link",
          },
        )

      SECTION_REF = { "$ref" => "#/$defs/section" }.freeze
      SECTION_SCHEMA =
        DiscourseMcp::OutputSchema.object(
          optional: %w[links items type],
          id: DiscourseMcp::OutputSchema::INTEGER,
          text: DiscourseMcp::OutputSchema::STRING,
          type: {
            const: "section",
          },
          links: DiscourseMcp::OutputSchema::ARRAY.merge(items: LINK_SCHEMA),
          items:
            DiscourseMcp::OutputSchema::ARRAY.merge(
              items: {
                oneOf: [LINK_ITEM_SCHEMA, SECTION_REF.merge(required: %w[type])],
              },
            ),
        ).merge(oneOf: [{ required: %w[links] }, { required: %w[items] }])

      SECTION_OUTPUT_SCHEMA =
        DiscourseMcp::OutputSchema.object(
          sections:
            DiscourseMcp::OutputSchema::ARRAY.merge(
              items: SECTION_REF.merge(not: { required: %w[type] }),
            ),
        ).merge("$defs" => { section: SECTION_SCHEMA })

      PAGE_ENTRY_SCHEMA = {
        oneOf: [
          DiscourseMcp::OutputSchema.object(
            type: {
              const: "section",
            },
            id: DiscourseMcp::OutputSchema::INTEGER,
            parent_section_id: DiscourseMcp::OutputSchema::INTEGER_OR_NULL,
            text: DiscourseMcp::OutputSchema::STRING,
          ),
          DiscourseMcp::OutputSchema.object(
            optional: LINK_OPTIONAL_FIELDS,
            **LINK_PROPERTIES,
            type: {
              const: "link",
            },
            section_id: DiscourseMcp::OutputSchema::INTEGER,
          ),
        ],
      }.freeze
      PAGE_OUTPUT_SCHEMA =
        DiscourseMcp::OutputSchema.object(
          entries: DiscourseMcp::OutputSchema::ARRAY.merge(items: PAGE_ENTRY_SCHEMA),
          next_offset: DiscourseMcp::OutputSchema::INTEGER_OR_NULL,
        )
      OUTPUT_SCHEMA = {
        :type => "object",
        "$defs" => SECTION_OUTPUT_SCHEMA.fetch("$defs"),
        :oneOf => [SECTION_OUTPUT_SCHEMA.except("$defs"), PAGE_OUTPUT_SCHEMA],
      }.freeze

      def self.call(arguments:, request_context:)
        category = ::Category.find_by(id: arguments.fetch("category_id"))

        IndexResult.new(category, request_context:).read(offset: arguments["offset"]&.to_i)
      rescue Discourse::NotFound
        raise DiscourseMcp::ToolError, I18n.t("mcp_tools.errors.category_not_found")
      end
    end

    class ListUnindexedTopics
      INPUT_SCHEMA = {
        type: "object",
        properties: {
          category_id: {
            type: "integer",
            minimum: 1,
          },
          page: {
            type: "integer",
            minimum: 0,
            maximum: Documentation::UnindexedTopicsList::MAX_PAGE,
            default: 0,
          },
        },
        required: %w[category_id],
        additionalProperties: false,
      }.freeze

      REQUIRED_SCOPES = ReadIndex::REQUIRED_SCOPES
      TOPIC_SCHEMA =
        DiscourseMcp::OutputSchema.object(
          id: DiscourseMcp::OutputSchema::INTEGER,
          title: DiscourseMcp::OutputSchema::STRING,
          slug: DiscourseMcp::OutputSchema::STRING,
          category_id: DiscourseMcp::OutputSchema::INTEGER,
        )
      OUTPUT_SCHEMA =
        DiscourseMcp::OutputSchema.object(
          topics: DiscourseMcp::OutputSchema::ARRAY.merge(items: TOPIC_SCHEMA),
          total_count: DiscourseMcp::OutputSchema::INTEGER,
          page: DiscourseMcp::OutputSchema::INTEGER,
          per_page: DiscourseMcp::OutputSchema::INTEGER,
        )

      def self.call(arguments:, request_context:)
        Documentation::UnindexedTopicsList.call(
          params: arguments,
          options: {
            exclude_saved_index: true,
          },
          guardian: request_context.guardian,
        ) do
          on_success do |topics:, total_count:, params:|
            DiscourseMcp::ToolHelpers.text_and_structured(
              topics:
                ActiveModel::ArraySerializer.new(
                  topics,
                  each_serializer: Documentation::UnindexedTopicSerializer,
                  root: false,
                ).as_json,
              total_count:,
              page: params.page.to_i,
              per_page: Documentation::UnindexedTopicsList::PAGE_SIZE,
            )
          end
          on_failed_contract do |contract|
            raise DiscourseMcp::ToolError, contract.errors.full_messages.join(", ")
          end
          on_model_not_found(:category) do
            raise DiscourseMcp::ToolError, I18n.t("mcp_tools.errors.category_not_found")
          end
          on_failed_policy(:can_list_topics) do
            raise DiscourseMcp::ToolError, I18n.t("mcp_tools.errors.category_not_found")
          end
          on_failure do
            raise DiscourseMcp::ToolError,
                  I18n.t("documentation.errors.unindexed_topics_unavailable")
          end
        end
      end
    end

    class PatchIndex
      INPUT_SCHEMA = {
        type: "object",
        properties: {
          category_id: {
            type: "integer",
            minimum: 1,
          },
          operation: {
            type: "string",
            enum: Documentation::IndexPatcher::OPERATIONS.keys,
          },
          title: {
            type: "string",
            minLength: 1,
            maxLength: Documentation::SidebarSection::MAX_TITLE_LENGTH,
          },
          section_id: {
            type: "integer",
            minimum: 1,
            description: "Section to move, remove, or edit.",
          },
          placement: {
            type: "string",
            enum: Documentation::IndexPatcher::PLACEMENTS,
            description:
              "Place a new or moved section before, after, or inside the relative section.",
          },
          relative_section_id: {
            type: "integer",
            minimum: 1,
            description: "Section used as the placement reference.",
          },
          topic_ids: {
            type: "array",
            items: {
              type: "integer",
              minimum: 1,
            },
            uniqueItems: true,
            maxItems: Documentation::Index::MAX_LINKS_PER_SECTION,
            description: "Topic IDs to link in the supplied order.",
          },
          topic_id: {
            type: "integer",
            minimum: 1,
            description: "Topic whose link to remove from the specified section.",
          },
        },
        required: %w[category_id operation],
        dependentRequired: {
          placement: %w[relative_section_id],
          relative_section_id: %w[placement],
        },
        oneOf:
          Documentation::IndexPatcher::OPERATIONS.map do |operation, required_fields|
            optional_fields = Documentation::IndexPatcher::OPTIONAL_FIELDS.fetch(operation, [])
            {
              properties: {
                operation: {
                  const: operation,
                },
              },
              required: required_fields.map(&:to_s),
              propertyNames: {
                enum: (%i[category_id operation] + required_fields + optional_fields).map(&:to_s),
              },
            }
          end,
        additionalProperties: false,
      }.freeze

      REQUIRED_SCOPES = %w[discourse-doc-categories:write_index].freeze
      ACKNOWLEDGMENT_SCHEMA =
        DiscourseMcp::OutputSchema.object(
          applied: {
            const: true,
          },
          category_id: DiscourseMcp::OutputSchema::INTEGER,
          read_offset: DiscourseMcp::OutputSchema::INTEGER,
        )
      OUTPUT_SCHEMA = {
        :type => "object",
        "$defs" => ReadIndex::SECTION_OUTPUT_SCHEMA.fetch("$defs"),
        :oneOf => [ReadIndex::SECTION_OUTPUT_SCHEMA.except("$defs"), ACKNOWLEDGMENT_SCHEMA],
      }.freeze

      def self.call(arguments:, request_context:)
        Documentation::IndexPatcher.call(params: arguments, guardian: request_context.guardian) do
          on_success { |category:| IndexResult.new(category, request_context:).patch }
          on_failed_contract do |contract|
            raise DiscourseMcp::ToolError, contract.errors.full_messages.join(", ")
          end
          on_failed_policy(:can_edit_index) do
            raise DiscourseMcp::ToolError, I18n.t("documentation.errors.index_admin_required")
          end
          on_model_not_found(:category) do
            raise DiscourseMcp::ToolError, I18n.t("mcp_tools.errors.category_not_found")
          end
          on_failed_policy(:index_editor_enabled) do
            raise DiscourseMcp::ToolError, I18n.t("documentation.errors.index_editor_unavailable")
          end
          on_failed_policy(:not_topic_managed) do
            raise DiscourseMcp::ToolError, I18n.t("documentation.errors.index_topic_managed")
          end
          on_failed_step(:prepare_patch) { |step| raise DiscourseMcp::ToolError, step.error }
          on_failed_step(:apply_patch) { |step| raise DiscourseMcp::ToolError, step.error }
          on_failure do
            raise DiscourseMcp::ToolError, I18n.t("documentation.errors.index_patch_failed")
          end
        end
      end
    end
  end
end
