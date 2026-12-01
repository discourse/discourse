# frozen_string_literal: true

module DiscourseMcp
  module Tools
    module CategorySupport
      BASIC_ATTRIBUTE_NAMES = %w[
        name
        slug
        description
        parent_category_id
        color
        text_color
        emoji
        icon
      ].freeze
      CATEGORY_SCHEMA =
        SchemaDefinition.object(
          id: SchemaDefinition::INTEGER,
          name: SchemaDefinition::STRING,
          slug: SchemaDefinition::STRING,
          description: SchemaDefinition::STRING_OR_NULL,
          parent_category_id: SchemaDefinition::INTEGER_OR_NULL,
          color: SchemaDefinition::STRING,
          text_color: SchemaDefinition::STRING,
          style_type: SchemaDefinition::STRING,
          emoji: SchemaDefinition::STRING_OR_NULL,
          icon: SchemaDefinition::STRING_OR_NULL,
          position: SchemaDefinition::INTEGER,
          topic_count: SchemaDefinition::INTEGER,
          can_delete: SchemaDefinition::BOOLEAN,
          updated_at: SchemaDefinition::STRING,
        )

      module_function

      def find_category!(category_id, guardian)
        guardian.ensure_can_create!(Category)
        category = Category.find_by(id: category_id)
        raise ToolError, I18n.t("mcp.errors.category_not_found") if category.blank?

        category
      end

      def category_json(category, guardian)
        {
          id: category.id,
          name: category.name,
          slug: category.slug,
          description: category.topic&.first_post&.raw || category.description_text,
          parent_category_id: category.parent_category_id,
          color: category.color,
          text_color: category.text_color,
          style_type: category.style_type,
          emoji: category.emoji,
          icon: category.icon,
          position: category.position,
          topic_count: category.topic_count,
          can_delete: guardian.can_delete?(category),
          updated_at: category.updated_at.iso8601,
        }
      end

      def basic_attributes(arguments)
        attributes = arguments.slice(*BASIC_ATTRIBUTE_NAMES)

        if arguments["emoji"].present?
          attributes["emoji"] = arguments["emoji"].strip.sub(/\A:+/, "").sub(/:+\z/, "")
          if attributes["emoji"].blank?
            raise ToolError, I18n.t("mcp.errors.category_emoji_required")
          end
          attributes["style_type"] = "emoji"
        elsif arguments["icon"].present?
          attributes["style_type"] = "icon"
        end

        attributes
      end
    end

    class CreateCategory
      REQUIRED_SCOPES = [Scopes::CATEGORIES_WRITE].freeze
      MAX_NAME_LENGTH = 50
      MAX_DESCRIPTION_LENGTH = CategoryCreator::MAX_DESCRIPTION_LENGTH
      MAX_STYLE_VALUE_LENGTH = 100
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[name],
          name: {
            type: "string",
            minLength: 1,
            maxLength: MAX_NAME_LENGTH,
          },
          color: {
            type: "string",
            pattern: "^(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{6})$",
          },
          text_color: {
            type: "string",
            pattern: "^(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{6})$",
          },
          emoji: {
            type: "string",
            minLength: 1,
            maxLength: MAX_STYLE_VALUE_LENGTH,
            description:
              "Emoji shortcode name without surrounding colons, for example dog or paw_prints. Colon-wrapped names are normalized.",
          },
          icon: {
            type: "string",
            minLength: 1,
            maxLength: MAX_STYLE_VALUE_LENGTH,
          },
          parent_category_id: {
            type: "integer",
            minimum: 1,
          },
          description: {
            type: "string",
            maxLength: MAX_DESCRIPTION_LENGTH,
          },
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          id: SchemaDefinition::INTEGER,
          slug: SchemaDefinition::STRING,
          name: SchemaDefinition::STRING,
        )

      def self.call(arguments:, request_context:)
        guardian = request_context.guardian
        category = CategoryCreator.create(guardian, category_attributes(arguments))
        if !category.persisted?
          message =
            category.errors.full_messages.to_sentence.presence ||
              I18n.t("mcp.errors.category_create_failed")
          raise ToolError, message
        end

        ToolHelpers.text_and_structured(id: category.id, slug: category.slug, name: category.name)
      end

      def self.category_attributes(arguments)
        CategorySupport.basic_attributes(arguments).except("slug")
      end
      private_class_method :category_attributes
    end

    class GetCategory
      REQUIRED_SCOPES = [Scopes::CATEGORIES_READ].freeze
      INPUT_SCHEMA = SchemaDefinition.object(category_id: { type: "integer", minimum: 1 })
      OUTPUT_SCHEMA = SchemaDefinition.object(category: CategorySupport::CATEGORY_SCHEMA)

      def self.call(arguments:, request_context:)
        guardian = request_context.guardian
        category = CategorySupport.find_category!(arguments.fetch("category_id"), guardian)
        guardian.ensure_can_edit!(category)
        ToolHelpers.text_and_structured(category: CategorySupport.category_json(category, guardian))
      end
    end

    class UpdateCategory
      REQUIRED_SCOPES = [Scopes::CATEGORIES_WRITE].freeze
      MAX_NAME_LENGTH = CreateCategory::MAX_NAME_LENGTH
      MAX_DESCRIPTION_LENGTH = CategoryUpdater::MAX_DESCRIPTION_LENGTH
      MAX_STYLE_VALUE_LENGTH = CreateCategory::MAX_STYLE_VALUE_LENGTH
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[category_id],
          category_id: {
            type: "integer",
            minimum: 1,
          },
          name: {
            type: "string",
            minLength: 1,
            maxLength: MAX_NAME_LENGTH,
          },
          slug: {
            type: "string",
            minLength: 1,
            maxLength: 255,
          },
          color: {
            type: "string",
            pattern: "^(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{6})$",
          },
          text_color: {
            type: "string",
            pattern: "^(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{6})$",
          },
          emoji: {
            type: "string",
            minLength: 1,
            maxLength: MAX_STYLE_VALUE_LENGTH,
            description:
              "Emoji shortcode name without surrounding colons, for example dog or paw_prints. Colon-wrapped names are normalized.",
          },
          icon: {
            type: "string",
            minLength: 1,
            maxLength: MAX_STYLE_VALUE_LENGTH,
          },
          parent_category_id: {
            type: %w[integer null],
            minimum: 1,
          },
          description: {
            type: "string",
            maxLength: MAX_DESCRIPTION_LENGTH,
          },
        )
      OUTPUT_SCHEMA = SchemaDefinition.object(category: CategorySupport::CATEGORY_SCHEMA)

      def self.call(arguments:, request_context:)
        guardian = request_context.guardian
        category = CategorySupport.find_category!(arguments.fetch("category_id"), guardian)
        attributes = CategorySupport.basic_attributes(arguments)
        raise ToolError, I18n.t("mcp.errors.category_update_required") if attributes.empty?

        if !CategoryUpdater.update(guardian, category, attributes)
          message =
            category.errors.full_messages.to_sentence.presence ||
              I18n.t("mcp.errors.category_update_failed")
          raise ToolError, message
        end

        ToolHelpers.text_and_structured(category: CategorySupport.category_json(category, guardian))
      end
    end

    class DeleteCategory
      REQUIRED_SCOPES = [Scopes::CATEGORIES_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          category_id: {
            type: "integer",
            minimum: 1,
          },
          expected_name: {
            type: "string",
            minLength: 1,
            maxLength: UpdateCategory::MAX_NAME_LENGTH,
          },
          confirm: SchemaDefinition::BOOLEAN,
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          deleted: SchemaDefinition::BOOLEAN,
          category_id: SchemaDefinition::INTEGER,
        )

      def self.call(arguments:, request_context:)
        guardian = request_context.guardian
        category = CategorySupport.find_category!(arguments.fetch("category_id"), guardian)
        guardian.ensure_can_delete!(category)

        if arguments["confirm"] != true
          raise ToolError, I18n.t("mcp.errors.category_delete_confirmation_required")
        end
        if arguments.fetch("expected_name") != category.name
          raise ToolError, I18n.t("mcp.errors.category_delete_name_mismatch")
        end

        category_id = category.id
        CategoryDestroyer.destroy(guardian, category)
        ToolHelpers.text_and_structured(deleted: true, category_id:)
      end
    end
  end
end
