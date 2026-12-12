# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class DeleteCategory < CategoryTool
        NameMismatch = Class.new(StandardError)

        TOOL_IDENTIFIER = "discourse_delete_category"
        INPUT_SCHEMA = DiscourseMcp::Tools::DeleteCategory::INPUT_SCHEMA
        LEGACY_NAME = "delete_category"

        def self.signature
          {
            name: name,
            description:
              "Permanently deletes an empty category. Categories that still contain topics or subcategories cannot be deleted; the result explains what is left and links to the category's settings so the administrator can handle it.",
            parameters: [
              *category_parameters(:category_id),
              {
                name: "reason",
                description: "Short explanation of why the category is being deleted",
                type: "string",
                required: true,
              },
            ],
          }
        end

        def self.available_for_context?(context)
          FindCategory.available_for_context?(context)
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
          if context.reviewable_id.present? && parameters[:expected_name].blank?
            return(
              error_response(
                I18n.t("discourse_ai.ai_bot.delete_category.errors.reapproval_required"),
              )
            )
          end
          perform_delete
        end

        def validation_error
          if !safe_conversation?
            return(
              error_response(
                I18n.t("discourse_ai.ai_bot.delete_category.errors.private_conversation_required"),
              )
            )
          end

          if category.blank?
            return error_response(I18n.t("discourse_ai.ai_bot.delete_category.errors.not_found"))
          end

          if !guardian.can_edit_category?(category)
            return error_response(I18n.t("discourse_ai.ai_bot.delete_category.errors.not_allowed"))
          end

          if reason.blank?
            return error_response(I18n.t("discourse_ai.ai_bot.delete_category.errors.no_reason"))
          end

          if (blocker = deletion_blocker)
            return error_response(blocker)
          end

          nil
        end

        def description_args
          {
            category_name:
              (
                if safe_conversation? && previewable?(category)
                  DiscourseAi::AiBot::ChatToolApproval.format_category(category)
                else
                  parameters[:category_id]
                end
              ),
          }
        end

        def approval_title
          return super if !safe_conversation? || !previewable?(category)

          I18n.t(
            "discourse_ai.ai_bot.chat_tool_approval.delete_category_title",
            category: DiscourseAi::AiBot::ChatToolApproval.format_category(category),
          )
        end

        def approval_details
          return super if !safe_conversation? || !previewable?(category)

          I18n.t("discourse_ai.ai_bot.chat_tool_approval.delete_category_details")
        end

        def approval_question
          I18n.t("discourse_ai.ai_bot.chat_tool_approval.delete_category_question")
        end

        def approval_parameters
          []
        end

        def parameters_for_approval
          super.merge(expected_name: category.name)
        end

        private

        def safe_conversation?
          # Approval replay is authorized separately and has no conversation context.
          context.reviewable_id.present? ||
            (context.user.present? && FindCategory.private_conversation?(context))
        end

        def settings_url
          "#{Discourse.base_url_no_prefix}#{category.slug_url_without_id}/edit/general"
        end

        def deletion_blocker
          blocker = CategoryDestroyer.deletion_blocker(category, include_topic_count: true)
          return if !blocker

          I18n.t(
            "discourse_ai.ai_bot.delete_category.errors.#{blocker.fetch(:reason)}",
            count: blocker[:count],
            name: category.name,
            url: settings_url,
          )
        end

        def perform_delete
          name = category.name
          guardian = self.guardian
          CategoryDestroyer.destroy_empty(guardian, category) do |target|
            guardian.ensure_can_see!(target)
            if context.reviewable_id.present? && parameters[:expected_name] != target.name
              raise NameMismatch
            end
          end

          {
            status: "success",
            message: I18n.t("discourse_ai.ai_bot.delete_category.success", name:),
          }
        rescue NameMismatch
          error_response(I18n.t("mcp.errors.category_delete_name_mismatch"))
        rescue Discourse::InvalidAccess
          if !guardian.can_see_category?(category)
            return error_response(I18n.t("discourse_ai.ai_bot.delete_category.errors.not_found"))
          end

          blocker = deletion_blocker if guardian.can_edit_category?(category)
          error_response(
            blocker || I18n.t("discourse_ai.ai_bot.delete_category.errors.not_allowed"),
          )
        end
      end
    end
  end
end
