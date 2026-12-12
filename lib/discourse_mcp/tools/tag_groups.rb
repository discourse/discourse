# frozen_string_literal: true

module DiscourseMcp
  module Tools
    module TagGroupSupport
      TAG_SCHEMA =
        SchemaDefinition.object(
          id: SchemaDefinition.integer,
          name: SchemaDefinition.string,
          slug: SchemaDefinition.string,
        )
      GROUP_SCHEMA =
        SchemaDefinition.object(
          id: SchemaDefinition.integer,
          name: SchemaDefinition.string,
          tags: SchemaDefinition.array(items: TAG_SCHEMA),
          parent_tag: SchemaDefinition.array(items: TAG_SCHEMA),
          one_per_topic: SchemaDefinition::BOOLEAN,
          permissions: SchemaDefinition::OBJECT,
        )

      ID_SCHEMA = SchemaDefinition.integer(minimum: 1).freeze
      NAME_SCHEMA = SchemaDefinition.string(min_length: 1, max_length: 100).freeze
      SELECTOR_SCHEMA = {
        oneOf: [SchemaDefinition.object(id: ID_SCHEMA), SchemaDefinition.object(name: NAME_SCHEMA)],
      }.freeze
      INPUT_PROPERTIES = {
        name: NAME_SCHEMA,
        tags: SchemaDefinition.array(items: SELECTOR_SCHEMA, max_items: 1000),
        parent_tag: {
          anyOf: [SELECTOR_SCHEMA, { type: "null" }],
        },
        one_per_topic: SchemaDefinition::BOOLEAN,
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
          additionalProperties: SchemaDefinition.string(enum: %w[full readonly]),
        },
        allow_tag_creation: SchemaDefinition::BOOLEAN,
      }.freeze

      module_function

      def find!(guardian, id)
        guardian.ensure_can_admin_tag_groups!
        TagGroup.find_by(id:) || raise(ToolError, I18n.t("mcp.errors.tag_group_not_found"))
      end

      def json(group)
        TagGroupSerializer.new(group, root: false).as_json
      end
    end

    class SearchTagGroups
      REQUIRED_SCOPES = [Scopes::CONTENT_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: [],
          q: SchemaDefinition.string(max_length: 250),
          names:
            SchemaDefinition.array(
              items: TagGroupSupport::NAME_SCHEMA,
              min_items: 1,
              max_items: 100,
            ),
          limit: SchemaDefinition.integer(minimum: 1, maximum: 1000),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          results:
            SchemaDefinition.array(
              items:
                SchemaDefinition.object(
                  name: SchemaDefinition.string,
                  tags: SchemaDefinition.array(items: TagGroupSupport::TAG_SCHEMA),
                ),
            ),
          limit: SchemaDefinition.integer,
          truncated: SchemaDefinition::BOOLEAN,
        )

      def self.call(arguments:, request_context:)
        limit = arguments.fetch("limit", 100)
        search =
          TagGroupSearch.search_page(
            request_context.guardian,
            q: arguments["q"],
            names: arguments["names"],
            limit:,
          )
        ToolHelpers.text_and_structured(
          results: search.results,
          limit:,
          truncated: search.truncated,
        )
      end
    end

    class ListTagGroups
      REQUIRED_SCOPES = [Scopes::TAG_GROUPS_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: [],
          limit: SchemaDefinition.integer(minimum: 1, maximum: 100),
          offset: SchemaDefinition.integer(minimum: 0, maximum: 1_000_000),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          tag_groups: SchemaDefinition.array(items: TagGroupSupport::GROUP_SCHEMA),
          has_more: SchemaDefinition::BOOLEAN,
        )

      def self.call(arguments:, request_context:)
        limit = arguments.fetch("limit", 100)
        groups =
          TagGroup.page_for_staff(
            request_context.guardian,
            limit:,
            offset: arguments.fetch("offset", 0),
          )
        ToolHelpers.text_and_structured(
          tag_groups: groups.first(limit).map { |group| TagGroupSupport.json(group) },
          has_more: groups.length > limit,
        )
      end
    end

    class GetTagGroup
      REQUIRED_SCOPES = [Scopes::TAG_GROUPS_READ].freeze
      INPUT_SCHEMA = SchemaDefinition.object(tag_group_id: TagGroupSupport::ID_SCHEMA)
      OUTPUT_SCHEMA = SchemaDefinition.object(tag_group: TagGroupSupport::GROUP_SCHEMA)

      def self.call(arguments:, request_context:)
        request_context.guardian.ensure_is_staff!
        group = TagGroup.find_by(id: arguments.fetch("tag_group_id"))
        raise ToolError, I18n.t("mcp.errors.tag_group_not_found") unless group
        ToolHelpers.text_and_structured(tag_group: TagGroupSupport.json(group))
      end
    end

    class CreateTagGroup
      REQUIRED_SCOPES = [Scopes::TAG_GROUPS_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(required: %w[name], **TagGroupSupport::INPUT_PROPERTIES)
      OUTPUT_SCHEMA = GetTagGroup::OUTPUT_SCHEMA

      def self.call(arguments:, request_context:)
        guardian = request_context.guardian
        guardian.ensure_can_admin_tag_groups!
        group =
          TagGroupCreator.create(
            guardian,
            TagGroupUpdater.resolve_tool_attributes!(
              arguments.except("allow_tag_creation"),
              allow_tag_creation: arguments["allow_tag_creation"] == true,
            ),
          )
        raise ToolError, group.errors.full_messages.to_sentence unless group.persisted?
        ToolHelpers.text_and_structured(tag_group: TagGroupSupport.json(group))
      rescue TagGroupUpdater::InvalidToolAttributes => error
        raise ToolError, error.message
      end
    end

    class UpdateTagGroup
      REQUIRED_SCOPES = [Scopes::TAG_GROUPS_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[tag_group_id],
          **TagGroupSupport::INPUT_PROPERTIES,
          tag_group_id: TagGroupSupport::ID_SCHEMA,
        )
      OUTPUT_SCHEMA = GetTagGroup::OUTPUT_SCHEMA

      def self.call(arguments:, request_context:)
        guardian = request_context.guardian
        group = TagGroupSupport.find!(guardian, arguments.fetch("tag_group_id"))
        attributes =
          TagGroupUpdater.resolve_tool_attributes!(
            arguments.except("allow_tag_creation"),
            allow_tag_creation: arguments["allow_tag_creation"] == true,
          )
        raise ToolError, I18n.t("mcp.errors.tag_group_update_required") if attributes.empty?
        unless TagGroupUpdater.update(guardian, group, attributes, partial: true)
          raise ToolError, group.errors.full_messages.to_sentence
        end
        ToolHelpers.text_and_structured(tag_group: TagGroupSupport.json(group.reload))
      rescue TagGroupUpdater::InvalidToolAttributes => error
        raise ToolError, error.message
      end
    end

    class DeleteTagGroup
      REQUIRED_SCOPES = [Scopes::TAG_GROUPS_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          tag_group_id: TagGroupSupport::ID_SCHEMA,
          expected_name: TagGroupSupport::NAME_SCHEMA,
          confirm: SchemaDefinition::BOOLEAN,
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          deleted: SchemaDefinition::BOOLEAN,
          tag_group_id: SchemaDefinition.integer,
        )

      def self.call(arguments:, request_context:)
        guardian = request_context.guardian
        group = TagGroupSupport.find!(guardian, arguments.fetch("tag_group_id"))
        unless arguments["confirm"] == true
          raise ToolError, I18n.t("mcp.errors.tag_group_delete_confirmation")
        end
        TagGroupDestroyer.destroy(guardian, group, expected_name: arguments.fetch("expected_name"))
        ToolHelpers.text_and_structured(deleted: true, tag_group_id: group.id)
      rescue TagGroupDestroyer::NameMismatch
        raise ToolError, I18n.t("mcp.errors.tag_group_delete_confirmation")
      end
    end
  end
end
