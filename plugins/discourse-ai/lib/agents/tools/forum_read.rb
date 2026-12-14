# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      module ForumRead
        private

        def read_snapshot
          context.history_snapshot || context.parent_history_snapshot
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

        # anonymous reads do not depend on the requester, so history need not recheck them
        def record_forum_reads(guardian, **ids)
          read_snapshot&.record_forum_reads(**ids) if guardian.authenticated?
        end
      end
    end
  end
end
