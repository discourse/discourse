# frozen_string_literal: true

module Jobs
  class ExecuteApprovedAiToolAction < ::Jobs::Scheduled
    every 5.minutes
    sidekiq_options retry: false

    PAYLOAD_SQL = Reviewable::QUERYABLE_PAYLOAD_SQL
    EXECUTION_STATUS_SQL = "#{PAYLOAD_SQL} -> 'tool_execution' ->> 'status'"
    FOLLOW_UP_SQL = <<~SQL
      #{EXECUTION_STATUS_SQL} IN ('succeeded', 'failed')
      AND #{PAYLOAD_SQL} ->> 'continuation_started_at' IS NULL
      AND #{PAYLOAD_SQL} ->> 'continuation_failed_at' IS NULL
      AND #{PAYLOAD_SQL} -> 'tool_execution' ->> 'continuation_skipped_at' IS NULL
      AND (#{PAYLOAD_SQL} ->> 'continuation' IS NOT NULL OR #{PAYLOAD_SQL} ->> 'chat_message_id' IS NOT NULL)
    SQL
    # match idx_reviewables_on_outstanding_ai_tool_actions, including for prepared queries
    OUTSTANDING_WORK_SQL = <<~SQL
      reviewables.type = 'ReviewableAiToolAction' AND reviewables.status = 1
      AND (#{EXECUTION_STATUS_SQL} IN ('pending', 'running') OR (#{FOLLOW_UP_SQL}))
    SQL
    BATCH_SIZE = 20
    CLAIM_TIMEOUT = 1.hour

    def execute(args)
      if (id = args[:reviewable_id])
        run_action(ReviewableAiToolAction.find_by(id:))
      else
        recover_pending_actions
        recover_follow_ups
      end
    end

    private

    def recover_pending_actions
      ReviewableAiToolAction
        .where(OUTSTANDING_WORK_SQL)
        .where(
          "#{EXECUTION_STATUS_SQL} = 'pending' OR (#{EXECUTION_STATUS_SQL} = 'running' AND updated_at < ?)",
          CLAIM_TIMEOUT.ago,
        )
        .order(:id)
        .limit(BATCH_SIZE)
        .pluck(:id)
        .each { |reviewable_id| Jobs.enqueue(:execute_approved_ai_tool_action, reviewable_id:) }
    end

    def recover_follow_ups
      ReviewableAiToolAction
        .where(OUTSTANDING_WORK_SQL)
        .where(FOLLOW_UP_SQL)
        .order(:id)
        .limit(BATCH_SIZE)
        .pluck(:id)
        .each { |reviewable_id| Jobs.enqueue(:resume_ai_tool_approval, reviewable_id:) }
    end

    def run_action(reviewable)
      return unless reviewable

      claimed =
        reviewable.with_lock do
          execution = reviewable.payload["tool_execution"]
          next unless reviewable.approved? && execution

          if execution["status"] == "pending"
            execution["status"] = "running"
            reviewable.save!
            true
          elsif execution["status"] == "running" && reviewable.updated_at < CLAIM_TIMEOUT.ago
            # an interrupted action may already have applied a change
            execution["status"] = "unknown"
            execution["result"] = failure("background_execution_interrupted").merge(
              status: "unknown",
            )
            reviewable.save!
            false
          end
        end
      return unless claimed

      result = invoke(reviewable)
      reviewable.with_lock do
        if %w[running unknown].include?(reviewable.payload.dig("tool_execution", "status"))
          finish(reviewable, result)
        end
      end
    end

    def invoke(reviewable)
      performer =
        User.real.activated.not_staged.not_suspended.find_by(
          id: reviewable.payload.dig("tool_execution", "performer_id"),
        )
      reviewable.execute_approved_tool!(performer)
    rescue ReviewableAiToolAction::ToolConfigurationChanged
      failure("tool_configuration_changed")
    rescue Discourse::InvalidAccess
      { status: "error", error: I18n.t("invalid_access") }
    rescue => error
      Discourse.warn_exception(error, message: "Error running an approved AI tool")
      failure("background_execution_failed")
    end

    def finish(reviewable, result)
      execution = reviewable.payload.fetch("tool_execution")
      execution["status"] = result[:status].to_s == "error" ? "failed" : "succeeded"
      execution["result"] = result
      continuation = reviewable.payload["continuation"]
      continuation["tool_result"] = result if continuation
      reviewable.save!
      if continuation || reviewable.payload["chat_message_id"].present?
        DB.after_commit { Jobs.enqueue(:resume_ai_tool_approval, reviewable_id: reviewable.id) }
      end
    end

    def failure(key)
      { status: "error", error: I18n.t("discourse_ai.reviewables.ai_tool_action.#{key}") }
    end
  end
end
