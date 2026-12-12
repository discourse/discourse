# frozen_string_literal: true

module DiscourseMcp
  module Tools
    module CategorySupport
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
    end

    class CreateCategory
      REQUIRED_SCOPES = [Scopes::CATEGORIES_WRITE].freeze
      MAX_NAME_LENGTH = 50
      MAX_DESCRIPTION_LENGTH = CategoryCreator::MAX_DESCRIPTION_LENGTH
      MAX_STYLE_VALUE_LENGTH = 100
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[name],
          name:
            SchemaDefinition.string(
              min_length: 1,
              max_length: MAX_NAME_LENGTH,
              description: "The category name",
            ),
          color:
            SchemaDefinition.string(
              pattern: "^(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{6})$",
              description: "The background color as a hex code (for example, 0088CC)",
            ),
          text_color:
            SchemaDefinition.string(
              pattern: "^(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{6})$",
              description: "The text color as a hex code (for example, FFFFFF)",
            ),
          emoji:
            SchemaDefinition.string(
              min_length: 1,
              max_length: MAX_STYLE_VALUE_LENGTH,
              description:
                "Emoji shortcode name without surrounding colons, for example dog or paw_prints. Colon-wrapped names are normalized.",
            ),
          icon: SchemaDefinition.string(min_length: 1, max_length: MAX_STYLE_VALUE_LENGTH),
          parent_category_id:
            SchemaDefinition.integer(
              minimum: 1,
              description: "The parent category ID, for a subcategory",
            ),
          description:
            SchemaDefinition.string(
              max_length: MAX_DESCRIPTION_LENGTH,
              description: "The category description",
            ),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          id: SchemaDefinition.integer,
          slug: SchemaDefinition.string,
          name: SchemaDefinition.string,
        )

      def self.call(arguments:, request_context:)
        attributes = CategorySettings.normalize_attributes(arguments).except("slug")
        category = CategoryCreator.create(request_context.guardian, attributes)
        if !category.persisted?
          message =
            category.errors.full_messages.to_sentence.presence ||
              I18n.t("mcp.errors.category_create_failed")
          raise ToolError, message
        end

        ToolHelpers.text_and_structured(id: category.id, slug: category.slug, name: category.name)
      rescue CategorySettings::InvalidEmoji
        raise ToolError, I18n.t("mcp.errors.category_emoji_required")
      end
    end

    class GetCategory
      REQUIRED_SCOPES = [Scopes::CATEGORIES_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          category_id: SchemaDefinition.integer(minimum: 1, description: "The category ID to read"),
        )
      OUTPUT_SCHEMA = SchemaDefinition.object(category: CategorySupport::CATEGORY_SCHEMA)

      def self.call(arguments:, request_context:)
        guardian = request_context.guardian
        category =
          CategorySettings.find_editable!(
            arguments.fetch("category_id"),
            guardian:,
            require_visibility: false,
          )
        ToolHelpers.text_and_structured(
          category: CategorySettingsSerializer.new(category, scope: guardian, root: false).as_json,
        )
      rescue ActiveRecord::RecordNotFound
        raise ToolError, I18n.t("mcp.errors.category_not_found")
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
          category_id:
            SchemaDefinition.integer(minimum: 1, description: "The category ID to update"),
          name:
            SchemaDefinition.string(
              min_length: 1,
              max_length: MAX_NAME_LENGTH,
              description: "The new category name",
            ),
          slug: SchemaDefinition.string(min_length: 1, max_length: 255),
          color:
            SchemaDefinition.string(
              pattern: "^(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{6})$",
              description: "The new background color as a hex code (for example, 0088CC)",
            ),
          text_color:
            SchemaDefinition.string(
              pattern: "^(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{6})$",
              description: "The new text color as a hex code (for example, FFFFFF)",
            ),
          emoji:
            SchemaDefinition.string(
              min_length: 1,
              max_length: MAX_STYLE_VALUE_LENGTH,
              description:
                "Emoji shortcode name without surrounding colons, for example dog or paw_prints. Colon-wrapped names are normalized.",
            ),
          icon: SchemaDefinition.string(min_length: 1, max_length: MAX_STYLE_VALUE_LENGTH),
          parent_category_id: SchemaDefinition.integer(nullable: true, minimum: 1),
          description:
            SchemaDefinition.string(
              max_length: MAX_DESCRIPTION_LENGTH,
              description: "The new description. Pass an empty string to clear it.",
            ),
        )
      OUTPUT_SCHEMA = SchemaDefinition.object(category: CategorySupport::CATEGORY_SCHEMA)

      def self.call(arguments:, request_context:)
        guardian = request_context.guardian
        guardian.ensure_can_create!(Category)
        category = Category.find(arguments.fetch("category_id"))
        attributes = CategorySettings.normalize_attributes(arguments)
        raise ToolError, I18n.t("mcp.errors.category_update_required") if attributes.empty?

        if !CategoryUpdater.update(guardian, category, attributes)
          message =
            category.errors.full_messages.to_sentence.presence ||
              I18n.t("mcp.errors.category_update_failed")
          raise ToolError, message
        end

        ToolHelpers.text_and_structured(
          category: CategorySettingsSerializer.new(category, scope: guardian, root: false).as_json,
        )
      rescue ActiveRecord::RecordNotFound
        raise ToolError, I18n.t("mcp.errors.category_not_found")
      rescue CategorySettings::InvalidEmoji
        raise ToolError, I18n.t("mcp.errors.category_emoji_required")
      end
    end

    class DeleteCategory
      REQUIRED_SCOPES = [Scopes::CATEGORIES_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          category_id:
            SchemaDefinition.integer(minimum: 1, description: "The category ID to delete"),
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
        guardian.ensure_can_create!(Category)
        category = Category.find(arguments.fetch("category_id"))
        guardian.ensure_can_delete!(category)

        if arguments["confirm"] != true
          raise ToolError, I18n.t("mcp.errors.category_delete_confirmation_required")
        end
        category_id = category.id
        CategoryDestroyer.destroy_empty(guardian, category) do |target|
          if arguments.fetch("expected_name") != target.name
            raise ToolError, I18n.t("mcp.errors.category_delete_name_mismatch")
          end
        end
        ToolHelpers.text_and_structured(deleted: true, category_id:)
      rescue ActiveRecord::RecordNotFound
        raise ToolError, I18n.t("mcp.errors.category_not_found")
      end
    end
  end
end
