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
          id: SchemaDefinition.integer,
          name: SchemaDefinition.string,
          slug: SchemaDefinition.string,
          description: SchemaDefinition.string(nullable: true),
          parent_category_id: SchemaDefinition.integer(nullable: true),
          color: SchemaDefinition.string,
          text_color: SchemaDefinition.string,
          style_type: SchemaDefinition.string,
          emoji: SchemaDefinition.string(nullable: true),
          icon: SchemaDefinition.string(nullable: true),
          position: SchemaDefinition.integer,
          topic_count: SchemaDefinition.integer,
          can_delete: SchemaDefinition::BOOLEAN,
          updated_at: SchemaDefinition.string,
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
          name: SchemaDefinition.string(min_length: 1, max_length: MAX_NAME_LENGTH),
          color: SchemaDefinition.string(pattern: "^(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{6})$"),
          text_color: SchemaDefinition.string(pattern: "^(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{6})$"),
          emoji:
            SchemaDefinition.string(
              min_length: 1,
              max_length: MAX_STYLE_VALUE_LENGTH,
              description:
                "Emoji shortcode name without surrounding colons, for example dog or paw_prints. Colon-wrapped names are normalized.",
            ),
          icon: SchemaDefinition.string(min_length: 1, max_length: MAX_STYLE_VALUE_LENGTH),
          parent_category_id: SchemaDefinition.integer(minimum: 1),
          description: SchemaDefinition.string(max_length: MAX_DESCRIPTION_LENGTH),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          id: SchemaDefinition.integer,
          slug: SchemaDefinition.string,
          name: SchemaDefinition.string,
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
      INPUT_SCHEMA = SchemaDefinition.object(category_id: SchemaDefinition.integer(minimum: 1))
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
          category_id: SchemaDefinition.integer(minimum: 1),
          name: SchemaDefinition.string(min_length: 1, max_length: MAX_NAME_LENGTH),
          slug: SchemaDefinition.string(min_length: 1, max_length: 255),
          color: SchemaDefinition.string(pattern: "^(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{6})$"),
          text_color: SchemaDefinition.string(pattern: "^(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{6})$"),
          emoji:
            SchemaDefinition.string(
              min_length: 1,
              max_length: MAX_STYLE_VALUE_LENGTH,
              description:
                "Emoji shortcode name without surrounding colons, for example dog or paw_prints. Colon-wrapped names are normalized.",
            ),
          icon: SchemaDefinition.string(min_length: 1, max_length: MAX_STYLE_VALUE_LENGTH),
          parent_category_id: SchemaDefinition.integer(nullable: true, minimum: 1),
          description: SchemaDefinition.string(max_length: MAX_DESCRIPTION_LENGTH),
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
          category_id: SchemaDefinition.integer(minimum: 1),
          expected_name:
            SchemaDefinition.string(min_length: 1, max_length: UpdateCategory::MAX_NAME_LENGTH),
          confirm: SchemaDefinition::BOOLEAN,
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          deleted: SchemaDefinition::BOOLEAN,
          category_id: SchemaDefinition.integer,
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
