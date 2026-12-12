# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class EditCategory < CategoryTool
        TOOL_IDENTIFIER = "discourse_update_category"
        INPUT_SCHEMA = DiscourseMcp::Tools::UpdateCategory::INPUT_SCHEMA
        LEGACY_NAME = "edit_category"
        EDITABLE_PARAMS = %i[name description color text_color].freeze

        def self.signature
          {
            name: name,
            description:
              "Edits an existing category's name, description, or colors. Only include fields the administrator explicitly asked to change; omit other fields. At least one editable field must be provided.",
            parameters: [
              *category_parameters(:category_id, *EDITABLE_PARAMS),
              {
                name: "reason",
                description: "Short explanation of why the category is being edited",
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
          perform_edit
        end

        def validation_error
          if category.blank?
            return error_response(I18n.t("discourse_ai.ai_bot.edit_category.errors.not_found"))
          end

          if changes.blank?
            return(
              error_response(I18n.t("discourse_ai.ai_bot.edit_category.errors.nothing_to_edit"))
            )
          end

          if reason.blank?
            return error_response(I18n.t("discourse_ai.ai_bot.edit_category.errors.no_reason"))
          end

          if !CategoryUpdater.valid?(category, changes)
            error_response(category.errors.full_messages.to_sentence)
          end
        end

        def description_args
          {
            category_id: parameters[:category_id],
            category_name:
              (
                if previewable?(category)
                  DiscourseAi::AiBot::ChatToolApproval.format_category(category)
                else
                  parameters[:category_id]
                end
              ),
            fields: changes.keys.map { |field| "`#{field}`" }.join(", "),
          }
        end

        def summary
          return super if changes.empty?

          fields =
            changes.keys.map do |field|
              I18n.t("discourse_ai.ai_bot.chat_tool_approval.category_fields.#{field}")
            end
          I18n.t(
            "discourse_ai.ai_bot.chat_tool_approval.category_summary",
            fields: fields.to_sentence,
          )
        end

        def approval_title
          return super if !previewable?(category)

          I18n.t(
            "discourse_ai.ai_bot.chat_tool_approval.category_title",
            category: DiscourseAi::AiBot::ChatToolApproval.format_category(category),
          )
        end

        def approval_changes
          return [] if !previewable?(category)

          changes.map do |field, value|
            change = {
              label:
                I18n.t("discourse_ai.ai_bot.chat_tool_approval.category_change_label.#{field}"),
              before:
                current_value(field).presence ||
                  I18n.t("discourse_ai.ai_bot.chat_tool_approval.empty_value"),
              after:
                value.to_s.presence || I18n.t("discourse_ai.ai_bot.chat_tool_approval.empty_value"),
            }
            if %i[color text_color].include?(field)
              change[:before_color] = category.public_send(field)
              change[:after_color] = value
            end
            change
          end
        end

        def approval_details
          return super if !previewable?(category)

          changes
            .map do |field, value|
              I18n.t(
                "discourse_ai.ai_bot.chat_tool_approval.category_change",
                field: I18n.t("discourse_ai.ai_bot.chat_tool_approval.category_fields.#{field}"),
                before: DiscourseAi::AiBot::ChatToolApproval.format_value(current_value(field)),
                after: DiscourseAi::AiBot::ChatToolApproval.format_value(value),
              )
            end
            .join("\n\n")
        end

        def approval_parameters
          []
        end

        private

        def current_value(field)
          field == :description ? current_description : category.public_send(field).to_s
        end

        def current_description
          CategorySettings.description(category, plain_text: true)
        end

        def changes
          @changes ||=
            CategorySettings
              .normalize_attributes(parameters.slice(*EDITABLE_PARAMS))
              .symbolize_keys
              .reject do |field, value|
                value.nil? || (field != :description && value.blank?) ||
                  (category && current_value(field).strip == value.to_s.strip)
              end
        end

        def perform_edit
          if CategoryUpdater.update(guardian, category, changes)
            message =
              if previewable?(category)
                I18n.t("discourse_ai.ai_bot.edit_category.success", name: category.name)
              else
                I18n.t("discourse_ai.ai_bot.edit_category.success_without_name")
              end
            { status: "success", message: }
          else
            error_response(category.errors.full_messages.to_sentence)
          end
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.edit_category.errors.not_allowed"))
        end
      end
    end
  end
end
