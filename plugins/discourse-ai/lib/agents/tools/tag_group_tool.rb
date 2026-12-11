# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class TagGroupTool < RequesterOwnedWriteTool
        def self.mandatory_approval?
          true
        end

        def validation_error
          guardian = requester_guardian!
          guardian.ensure_can_admin_tag_groups!
          schema_arguments!
          super
        rescue RequesterConversationRequired
          private_write_error
        rescue Discourse::InvalidAccess
          error_response(I18n.t("invalid_access"))
        rescue Discourse::InvalidParameters
          error_response(I18n.t("discourse_ai.ai_bot.community_tools.invalid_tag_group_arguments"))
        end

        private

        def tag_group!(guardian, id)
          guardian.ensure_can_admin_tag_groups!
          TagGroup.find_by(id:) || raise(Discourse::NotFound)
        end

        def tag_group_attributes(arguments)
          TagGroupUpdater.resolve_tool_attributes!(
            arguments,
            allow_tag_creation: arguments["allow_tag_creation"] == true,
          )
        end

        def tag_group_result(group)
          { tag_group: TagGroupSerializer.new(group, root: false).as_json }
        end

        def with_group_administration
          guardian = requester_guardian!
          guardian.ensure_can_admin_tag_groups!
          yield guardian, schema_arguments!
        rescue RequesterConversationRequired
          private_write_error
        rescue Discourse::InvalidAccess
          error_response(I18n.t("invalid_access"))
        rescue Discourse::NotFound
          error_response(I18n.t("mcp.errors.tag_group_not_found"))
        rescue Discourse::InvalidParameters
          error_response(I18n.t("discourse_ai.ai_bot.community_tools.invalid_tag_group_arguments"))
        rescue TagGroupUpdater::InvalidToolAttributes => error
          error_response(error.message)
        end
      end
    end
  end
end
