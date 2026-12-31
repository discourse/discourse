# frozen_string_literal: true

module DiscourseAi
  module ReviewableExtensions
    extend ActiveSupport::Concern

    class_methods do
      def viewable_by(user, guardian: nil, **options)
        guardian ||= user&.guardian
        result = super(user, guardian:, **options)
        return result if user.blank? || user.admin?

        result =
          result.where.not(type: ReviewableAiToolAction.sti_name, reviewable_by_moderator: false)

        visible_posts =
          guardian.reviewable_post_scope.where("posts.id = ai_tool_actions.post_id").select(1)

        result = result.where(<<~SQL, ai_tool_action: ReviewableAiToolAction.sti_name)
            NOT EXISTS (
              SELECT 1
              FROM ai_tool_actions
              WHERE reviewables.type = :ai_tool_action
                AND ai_tool_actions.id = reviewables.target_id
                AND ai_tool_actions.post_id IS NOT NULL
                AND NOT EXISTS (#{visible_posts.to_sql})
            )
          SQL

        return result if guardian.can_see_whispers?

        result.where(<<~SQL, ai_tool_action: ReviewableAiToolAction.sti_name)
          NOT (
            reviewables.type = :ai_tool_action
            AND COALESCE(reviewables.payload ->> 'whisper', 'false') = 'true'
          )
        SQL
      end
    end
  end
end
