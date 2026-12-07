# frozen_string_literal: true

module DiscourseAi
  module Summarization
    class ChatSummaryController < ::Chat::ApiController
      include AiCreditLimitHandler

      requires_plugin DiscourseAi::PLUGIN_NAME
      requires_plugin ::Chat::PLUGIN_NAME

      VALID_SINCE_VALUES = [1, 3, 6, 12, 24, 72, 168]

      def show
        after_message_id = params[:after_message_id].presence&.to_i
        since = params[:since].presence&.to_i

        if after_message_id
          raise Discourse::InvalidParameters.new(:after_message_id) if after_message_id <= 0
          since = nil
        elsif !VALID_SINCE_VALUES.include?(since)
          raise Discourse::InvalidParameters.new(:since)
        end

        channel = ::Chat::Channel.find(params[:channel_id])
        guardian.ensure_can_join_chat_channel!(channel)
        guardian.ensure_can_request_chat_summary!

        summarizer =
          DiscourseAi::Summarization.chat_channel_summary(
            channel,
            since,
            after_message_id: after_message_id,
          )
        raise Discourse::NotFound.new unless summarizer

        if summarizer.strategy.targets_data.empty?
          render json: {
                   summary: I18n.t("discourse_ai.summarization.chat.no_targets"),
                   empty: true,
                   done: true,
                 }
          return
        end

        RateLimiter.new(current_user, "channel_summary", 6, 5.minutes).performed!

        stream = ActiveModel::Type::Boolean.new.cast(params[:stream])

        if stream
          request_id = params[:request_id].presence&.to_s&.slice(0, 64)
          message_bus_last_id =
            MessageBus.last_id("/discourse-ai/summaries/chat-channel/#{channel.id}")

          Jobs.enqueue(
            :stream_chat_channel_ai_summary,
            channel_id: channel.id,
            user_id: current_user.id,
            since: since,
            after_message_id: after_message_id,
            request_id: request_id,
          )

          render json:
                   success_json.merge(
                     request_id: request_id,
                     message_bus_last_id: message_bus_last_id,
                   )
        else
          hijack do
            summary = summarizer.summarize(current_user)
            render json: {
                     summary: summary&.summarized_text,
                     algorithm: summarizer.bot.llm.llm_model.display_name,
                   }
          rescue LlmCreditAllocation::CreditLimitExceeded => e
            render_credit_limit_error(e)
          end
        end
      end
    end
  end
end
