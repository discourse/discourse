# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class GroupWriteTool < McpWriteTool
        def self.authorized_guardian?(guardian)
          guardian.is_admin? ||
            (guardian.is_staff? && GroupUser.where(user_id: guardian.user.id, owner: true).exists?)
        end

        # Group membership lists and requests may be restricted to admins or group owners.
        def self.reviewable_by_moderator?
          false
        end

        def approval_parameters
          [group_label, *super].compact
        end

        private

        def group_label
          return if parameters[:group_id].blank?
          return if !self.class.authorized_guardian?(actor_guardian)

          group = Group.visible_groups(actor_guardian.user).find_by(id: parameters[:group_id])
          return if !group || !actor_guardian.can_edit_group?(group)

          { label: "group", value: group.name }
        end

        def not_allowed_message
          I18n.t("discourse_ai.ai_bot.groups.errors.write_not_allowed")
        end
      end
    end
  end
end
