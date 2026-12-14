# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      module ForumRead
        private

        def read_snapshot
          context.history_snapshot || context.parent_history_snapshot
        end

        def record_tag_ids(ids, pm_tags: false)
          read_snapshot&.record_tag_ids(ids, pm_tags:)
        end

        def forum_guardian(private_access: options[:read_private])
          if private_access && context.user&.id
            guardian = context.forum_read_guardian || context.guardian || Guardian.new(context.user)
            if guardian.authenticated?
              read_snapshot&.record_forum_reader(guardian.user.id)
              return guardian
            end
          end

          Guardian.new
        end
      end
    end
  end
end
