# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class CreateCategory < CategoryTool
        TOOL_IDENTIFIER = "discourse_create_category"
        INPUT_SCHEMA = DiscourseMcp::Tools::CreateCategory::INPUT_SCHEMA
        LEGACY_NAME = "create_category"
        FIELDS = %i[name description parent_category_id color text_color].freeze

        def self.signature
          {
            name: name,
            description:
              "Creates a new category and returns its ID and full URL to link to it. Copy the returned URL unchanged; it already includes the category ID, so never append an ID or number. Create parent categories before their subcategories, and use #{ListCategories.name} to find parent category IDs.",
            parameters: [
              *category_parameters(*FIELDS),
              {
                name: "reason",
                description: "Short explanation of why the category is being created",
                type: "string",
                required: true,
              },
            ],
          }
        end

        def self.requires_approval?
          true
        end

        def self.attribute_to_approver?
          true
        end

        def invoke
          if (error = validation_error)
            return error
          end
          perform_create
        end

        def validation_error
          if parameters[:name].blank?
            return error_response(I18n.t("discourse_ai.ai_bot.create_category.errors.no_name"))
          end

          if reason.blank?
            return error_response(I18n.t("discourse_ai.ai_bot.create_category.errors.no_reason"))
          end

          candidate = CategoryCreator.prepare(guardian.user, category_arguments)
          if candidate.parent_category_id && !candidate.parent_category
            return(
              error_response(I18n.t("discourse_ai.ai_bot.create_category.errors.parent_not_found"))
            )
          end

          if candidate.errors.present? || !candidate.valid?
            error_response(candidate.errors.full_messages.to_sentence)
          end
        end

        def description_args
          { name: parameters[:name] }
        end

        def approval_title
          I18n.t(
            "discourse_ai.ai_bot.chat_tool_approval.create_category_title",
            name: DiscourseAi::AiBot::ChatToolApproval.format_value(parameters[:name]),
          )
        end

        def approval_question
          I18n.t("discourse_ai.ai_bot.chat_tool_approval.create_category_question")
        end

        def approval_show_description?
          false
        end

        def approval_parameters
          super.reject { |parameter| parameter[:label] == "name" || parameter[:value].blank? }
        end

        private

        def category_arguments
          CategorySettings.normalize_attributes(parameters.slice(*FIELDS).compact_blank)
        end

        def perform_create
          category = CategoryCreator.create(guardian, category_arguments)

          if category.persisted?
            {
              status: "success",
              category_id: category.id,
              url: "#{Discourse.base_url_no_prefix}#{category.url}",
              message: I18n.t("discourse_ai.ai_bot.create_category.success", name: category.name),
            }
          else
            error_response(category.errors.full_messages.to_sentence)
          end
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.create_category.errors.not_allowed"))
        end
      end
    end
  end
end
