# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class RepositoryReadTool < ForumReadTool
        WorkingTreeDisabled = Class.new(Discourse::InvalidParameters)

        private

        def repository_guardian
          guardian = read_guardian(require_private_conversation: true)
          guardian.ensure_is_admin!
          guardian
        end

        def repository_read_failure
          error_response(I18n.t("discourse_ai.ai_bot.forum_read.repository_access_required"))
        end

        def repository_error(error)
          error_response(I18n.t("mcp.errors.#{error.reason}"))
        end

        def source_mode(arguments)
          mode = arguments.fetch(:mode, "committed")
          if mode == "working_tree" && options[:include_working_tree] != true
            raise WorkingTreeDisabled
          end
          mode
        end
      end
    end
  end
end
