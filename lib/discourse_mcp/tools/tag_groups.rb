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
      ATTRIBUTES = %w[name tags parent_tag one_per_topic permissions].freeze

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

      def attributes(arguments)
        attributes = arguments.slice(*ATTRIBUTES).deep_dup
        attributes["parent_tag"] = Array.wrap(attributes["parent_tag"]) if attributes.key?(
          "parent_tag",
        )
        selectors = Array(attributes["tags"]) + Array(attributes["parent_tag"])
        named_selectors = selectors.select { |selector| selector.key?("name") }
        if named_selectors.present? && arguments["allow_tag_creation"] != true
          raise ToolError, I18n.t("mcp.errors.tag_group_tag_creation_confirmation")
        end
        ids = selectors.filter_map { |selector| selector["id"] }.uniq
        tags = Tag.where(id: ids)
        if named_selectors.present?
          names =
            named_selectors.flat_map do |selector|
              [selector["name"], DiscourseTagging.clean_tag(selector["name"])]
            end
          tags = tags.or(Tag.where_name(names.uniq))
        end
        tags = tags.pluck(:id, :name, :target_tag_id)
        canonical_ids = tags.to_h { |id, _name, target_id| [id, target_id || id] }
        if (ids - canonical_ids.keys).present?
          raise ToolError, I18n.t("mcp.errors.tag_group_unknown_tags")
        end
        canonical_ids_by_name = tags.to_h { |id, name, target_id| [name.downcase, target_id || id] }
        if named_selectors.any? { |selector|
             !canonical_ids_by_name.key?(selector["name"].downcase) &&
               DiscourseTagging.clean_tag(selector["name"]).blank?
           }
          raise ToolError, I18n.t("mcp.errors.tag_group_tags_unresolved")
        end
        resolved_tag_ids =
          selectors
            .filter_map do |selector|
              resolved_id =
                if selector.key?("id")
                  canonical_ids.fetch(selector["id"])
                else
                  canonical_ids_by_name.fetch(selector["name"].downcase) do
                    canonical_ids_by_name[DiscourseTagging.clean_tag(selector["name"]).downcase]
                  end
                end
              next unless resolved_id
              selector.replace("id" => resolved_id)
              resolved_id
            end
            .uniq
        if resolved_tag_ids.present? &&
             Tag.base_tags.where(id: resolved_tag_ids).count != resolved_tag_ids.length
          raise ToolError, I18n.t("mcp.errors.tag_group_unknown_tags")
        end
        if attributes["permissions"]
          ids = attributes["permissions"].keys.map(&:to_i) - [Group::AUTO_GROUPS[:everyone]]
          if Group.where(id: ids).count != ids.length
            raise ToolError, I18n.t("mcp.errors.tag_group_unknown_permission_groups")
          end
        end
        attributes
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
        ToolHelpers.text_and_structured(
          search!(
            guardian: request_context.guardian,
            q: arguments["q"],
            names: arguments["names"],
            limit: arguments["limit"],
          ),
        )
      end

      def self.search!(guardian:, q: nil, names: nil, limit: nil)
        limit ||= 100
        results = TagGroupSearch.search(guardian, q:, names:, limit:)
        { results:, limit:, truncated: results.length == limit }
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
        ToolHelpers.text_and_structured(
          list!(
            guardian: request_context.guardian,
            limit: arguments["limit"],
            offset: arguments["offset"],
          ),
        )
      end

      def self.list!(guardian:, limit: nil, offset: nil)
        guardian.ensure_is_staff!
        limit ||= 100
        groups =
          TagGroup
            .order(:name, :id)
            .offset(offset || 0)
            .limit(limit + 1)
            .preload(:parent_tag, :base_tags, :tag_group_permissions)
            .to_a
        {
          tag_groups: groups.first(limit).map { |group| TagGroupSupport.json(group) },
          has_more: groups.length > limit,
        }
      end
    end

    class GetTagGroup
      REQUIRED_SCOPES = [Scopes::TAG_GROUPS_READ].freeze
      INPUT_SCHEMA = SchemaDefinition.object(tag_group_id: TagGroupSupport::ID_SCHEMA)
      OUTPUT_SCHEMA = SchemaDefinition.object(tag_group: TagGroupSupport::GROUP_SCHEMA)

      def self.call(arguments:, request_context:)
        ToolHelpers.text_and_structured(
          read!(arguments.fetch("tag_group_id"), guardian: request_context.guardian),
        )
      end

      def self.read!(tag_group_id, guardian:)
        guardian.ensure_is_staff!
        group = TagGroup.find_by(id: tag_group_id)
        raise ToolError, I18n.t("mcp.errors.tag_group_not_found") unless group
        { tag_group: TagGroupSupport.json(group) }
      end
    end

    class CreateTagGroup
      REQUIRED_SCOPES = [Scopes::TAG_GROUPS_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(required: %w[name], **TagGroupSupport::INPUT_PROPERTIES)
      OUTPUT_SCHEMA = GetTagGroup::OUTPUT_SCHEMA

      def self.call(arguments:, request_context:)
        ToolHelpers.text_and_structured(create!(arguments, guardian: request_context.guardian))
      end

      def self.check!(arguments, guardian:)
        guardian.ensure_can_admin_tag_groups!
        attributes = TagGroupSupport.attributes(arguments)
        candidate = TagGroup.new(name: attributes["name"])
        raise ToolError, candidate.errors.full_messages.to_sentence unless candidate.valid?
        attributes
      end

      def self.create!(arguments, guardian:)
        attributes = check!(arguments, guardian:)
        group = TagGroupCreator.create(guardian, attributes)
        raise ToolError, group.errors.full_messages.to_sentence unless group.persisted?
        { tag_group: TagGroupSupport.json(group) }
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
        ToolHelpers.text_and_structured(update!(arguments, guardian: request_context.guardian))
      end

      def self.check!(arguments, guardian:)
        group = TagGroupSupport.find!(guardian, arguments.fetch("tag_group_id"))
        attributes = TagGroupSupport.attributes(arguments)
        raise ToolError, I18n.t("mcp.errors.tag_group_update_required") if attributes.empty?
        if attributes.key?("name") &&
             TagGroup
               .where("lower(name) = lower(?)", attributes["name"])
               .where.not(id: group.id)
               .exists?
          raise ToolError, group.errors.full_message(:name, I18n.t("errors.messages.taken"))
        end
        [group, attributes]
      end

      def self.update!(arguments, guardian:)
        group, attributes = check!(arguments, guardian:)
        unless TagGroupUpdater.update(guardian, group, attributes, partial: true)
          raise ToolError, group.errors.full_messages.to_sentence
        end
        { tag_group: TagGroupSupport.json(group.reload) }
      rescue ActiveRecord::RecordNotFound
        raise ToolError, I18n.t("mcp.errors.tag_group_not_found")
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
        ToolHelpers.text_and_structured(delete!(arguments, guardian: request_context.guardian))
      end

      def self.check!(arguments, guardian:)
        TagGroupSupport.find!(guardian, arguments.fetch("tag_group_id"))
      end

      def self.delete!(arguments, guardian:, require_confirmation: true)
        group = check!(arguments, guardian:)
        TagGroup.transaction do
          group.lock!
          if require_confirmation &&
               !(arguments["confirm"] == true && arguments["expected_name"] == group.name)
            raise ToolError, I18n.t("mcp.errors.tag_group_delete_confirmation")
          end
          TagGroupDestroyer.destroy(guardian, group)
        end
        { deleted: true, tag_group_id: group.id }
      rescue ActiveRecord::RecordNotFound
        raise ToolError, I18n.t("mcp.errors.tag_group_not_found")
      end
    end
  end
end
