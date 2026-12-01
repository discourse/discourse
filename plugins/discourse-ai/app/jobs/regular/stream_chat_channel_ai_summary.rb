# frozen_string_literal: true

module Jobs
  class StreamChatChannelAiSummary < ::Jobs::Base
    sidekiq_options retry: false

    def execute(args)
      return unless channel = ::Chat::Channel.find_by(id: args[:channel_id])
      return unless user = User.find_by(id: args[:user_id])

      guardian = user.guardian
      return unless guardian.can_join_chat_channel?(channel)
      return unless guardian.can_request_chat_summary?

      since = args[:since].presence&.to_i
      after_message_id = args[:after_message_id].presence&.to_i
      request_id = args[:request_id]
      if after_message_id.nil? &&
           !DiscourseAi::Summarization::ChatSummaryController::VALID_SINCE_VALUES.include?(since)
        return
      end

      summarizer =
        DiscourseAi::Summarization.chat_channel_summary(
          channel,
          since,
          after_message_id: after_message_id,
        )
      return if summarizer.nil?

      if summarizer.strategy.targets_data.empty?
        publish_update(
          channel,
          user,
          {
            done: true,
            empty: true,
            request_id: request_id,
            summary: I18n.t("discourse_ai.summarization.chat.no_targets"),
          },
        )
        return
      end

      streamed_summary = +""
      start = Time.now

      begin
        summary =
          summarizer.summarize(user) do |partial_summary|
            streamed_summary << partial_summary

            if (Time.now - start > 0.3) || Rails.env.test?
              publish_update(
                channel,
                user,
                { done: false, request_id: request_id, summary: streamed_summary },
              )
              start = Time.now
            end
          end

        publish_update(
          channel,
          user,
          {
            done: true,
            request_id: request_id,
            summary: summary&.summarized_text.to_s,
            algorithm: summarizer.bot.llm.llm_model.display_name,
          },
        )
      rescue LlmCreditAllocation::CreditLimitExceeded => e
        publish_credit_limit_error(channel, user, request_id, e)
      rescue StandardError => e
        Discourse.warn_exception(e, message: "Failed to stream chat channel AI summary")
        publish_update(
          channel,
          user,
          {
            done: true,
            error: true,
            request_id: request_id,
            message: I18n.t("discourse_ai.summarization.chat.error"),
          },
        )
      end
    end

    private

    def publish_update(channel, user, payload)
      MessageBus.publish(
        "/discourse-ai/summaries/chat-channel/#{channel.id}",
        payload,
        user_ids: [user.id],
      )
    end

    def publish_credit_limit_error(channel, user, request_id, exception)
      allocation = exception.allocation

      details = {}
      if allocation
        details[:reset_time_relative] = allocation.relative_reset_time
        details[:reset_time_absolute] = allocation.formatted_reset_time
      end

      publish_update(
        channel,
        user,
        {
          error: true,
          error_type: "credit_limit_exceeded",
          message: exception.message,
          details: details,
          request_id: request_id,
          done: true,
        },
      )
    end
  end
end
