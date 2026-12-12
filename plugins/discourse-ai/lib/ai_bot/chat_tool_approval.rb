# frozen_string_literal: true

module DiscourseAi
  module AiBot
    # Bridges the ReviewableAiToolAction approval queue to the Chat plugin's
    # interactive "blocks", so a moderator can approve/reject a bot-requested
    # action inline in a chat conversation — mirroring the inline card used in
    # the bot's PM/topic replies. Scoped to bot direct-message channels.
    module ChatToolApproval
      ACTION_PREFIX = "ai_tool_approval"
      QUEUE_NOTICE_FIELD = "discourse_ai_tool_approval_notice"

      def self.build_action_id(action, reviewable_id)
        "#{ACTION_PREFIX}::#{action}::#{reviewable_id}"
      end

      def self.parse_action_id(raw)
        prefix, action, reviewable_id = raw.to_s.split("::")
        return if prefix != ACTION_PREFIX
        return if !%w[approve reject].include?(action)
        return if reviewable_id.to_i <= 0

        { action: action, reviewable_id: reviewable_id.to_i }
      end

      def self.format_value(value)
        text = value.to_s
        text = I18n.t("discourse_ai.ai_bot.chat_tool_approval.empty_value") if text.empty?
        longest_run = text.scan(/`+/).map(&:length).max.to_i

        if text.include?("\n")
          fence = "`" * [3, longest_run + 1].max
          "\n#{fence}\n#{text}\n#{fence}\n"
        else
          delimiter = "`" * (longest_run + 1)
          "#{delimiter} #{text} #{delimiter}"
        end
      end

      def self.format_topic(topic)
        format_link(topic.title, topic.url)
      end

      # Approval cards are cooked as the bot user, which can't resolve hashtags
      # for categories it can't see, so private categories are linked by name.
      def self.format_category(category)
        return "##{category.slug_ref}::category" if !category.read_restricted

        format_link(category.name, category.url)
      end

      def self.format_link(text, url)
        title = CGI.escapeHTML(text).gsub(/[\\`*_\[\]]/) { |character| "\\#{character}" }
        "[#{title}](#{url})"
      end

      def self.full_review_required?(stored_parameters)
        public_parameters = AiToolAction.public_parameters(stored_parameters)
        public_parameters.each_value.any? do |value|
          text = value.is_a?(String) ? value : JSON.generate(value)
          text.length > Chat::Schemas::Confirmation::VALUE_MAX_LENGTH
        end
      end

      def self.full_review_notice(reviewable_id)
        I18n.t(
          "discourse_ai.ai_bot.chat_tool_approval.full_review_notice",
          review_url: "#{Discourse.base_path}/review/#{reviewable_id}",
        )
      end

      def self.truncate_value(value)
        value.to_s.truncate(Chat::Schemas::Confirmation::VALUE_MAX_LENGTH)
      end

      # Plain-text rendering of a card for consumers that only read the message
      # body (model replay, transcripts), so the proposal and its outcome are
      # not lost once they live in the block.
      def self.transcript_text(message)
        card = message.blocks&.find { |block| block["type"] == "confirmation" }
        return message.message if card.blank?

        lines = [card["title"]]
        if card["changes"].present?
          card["changes"].each do |change|
            lines << "#{change["label"]} #{change["before"]} → #{change["after"]}"
          end
        elsif card.fetch("show_description", true) && message.message.present?
          lines << [card["description_label"], message.message].compact.join(" ")
        end
        card["parameters"].to_a.each do |parameter|
          lines << "#{parameter["label"]}: #{parameter["value"]}"
        end
        lines << card["error"] if card["error"].present?
        lines << (card["status"].presence || I18n.t("discourse_ai.ai_bot.tool_pending_approval"))
        lines.join("\n")
      end

      def self.pending_blocks(reviewable_id, info: nil)
        [
          {
            type: info ? "confirmation" : "actions",
            schema_version: 1,
            **(
              if info
                {
                  title: info[:summary],
                  **(
                    info[:description_label] ? { description_label: info[:description_label] } : {}
                  ),
                  show_description: info.fetch(:show_description, true),
                  question: info[:question],
                  parameters:
                    (info[:parameters] || []).map do |parameter|
                      parameter.merge(value: truncate_value(parameter[:value]))
                    end,
                  changes:
                    (info[:changes] || []).map do |change|
                      change.merge(
                        before: truncate_value(change[:before]),
                        after: truncate_value(change[:after]),
                      )
                    end,
                }
              else
                {}
              end
            ),
            elements: [
              {
                type: "button",
                schema_version: 1,
                action_id: build_action_id("approve", reviewable_id),
                style: "default",
                text: {
                  type: "plain_text",
                  text: I18n.t("discourse_ai.ai_bot.chat_tool_approval.approve_label"),
                },
              },
              {
                type: "button",
                schema_version: 1,
                action_id: build_action_id("reject", reviewable_id),
                style: "default",
                text: {
                  type: "plain_text",
                  text: I18n.t("discourse_ai.ai_bot.chat_tool_approval.reject_label"),
                },
              },
            ],
          },
        ]
      end

      def self.handle_interaction(interaction, guardian: nil)
        return if interaction.blank? || guardian&.api_authenticated?

        parsed = parse_action_id(interaction.action&.dig("action_id"))
        return if parsed.blank?

        reviewable = ReviewableAiToolAction.find_by(id: parsed[:reviewable_id])
        return if reviewable.blank?

        user = interaction.user
        return if user.blank?

        # Same authorization as the review queue: only users who can see this
        # reviewable may act on it. Everyone else is silently ignored.
        return if !Reviewable.viewable_by(user, preload: false).exists?(id: reviewable.id)

        message = interaction.message

        if reviewable.pending?
          begin
            Reviewable.transaction(requires_new: true) do
              reviewable.perform(
                user,
                parsed[:action].to_sym,
                chat_message_id: message.id,
                version: reviewable.version,
                guardian:,
              )
            end
          rescue Reviewable::UpdateConflict
            reviewable.reload
          rescue StandardError => error
            if reviewable.reload.pending?
              append_error!(
                message,
                I18n.t(
                  "discourse_ai.ai_bot.chat_tool_approval.failed",
                  error: failure_reason(error),
                ),
              )
              return
            end
            Discourse.warn_exception(error, message: "Error after deciding an AI tool approval")
          end
        end

        resolve_inline_message!(reviewable, message.id)
      rescue StandardError => error
        Discourse.warn_exception(error, message: "Error resolving an AI tool approval card")
      end

      # Surfaces a user-facing reason for a failed action. Only the localized
      # messages our own flow raises (Discourse::InvalidAccess) are shown; any
      # other/unexpected exception falls back to a generic message so internal
      # error text is never leaked into the chat.
      def self.failure_reason(error)
        if error.is_a?(Discourse::InvalidAccess)
          if error.custom_message.present?
            return I18n.t(error.custom_message, error.custom_message_params || {})
          end
          return error.message if error.message.present?
        end

        I18n.t("discourse_ai.ai_bot.chat_tool_approval.unexpected_error")
      end

      def self.contains_action?(message, action_id)
        message&.blocks.to_a.any? do |block|
          block["elements"].to_a.any? { |element| element["action_id"] == action_id }
        end
      end

      def self.matches_source?(message, source:)
        message && source.chat_channel_id == message.chat_channel_id &&
          source_thread_ids(source).include?(message.thread_id)
      end

      def self.source_thread_ids(source)
        thread_ids = [source.thread_id]
        thread_ids << nil if source.thread&.original_message_id == source.id
        thread_ids.uniq
      end

      def self.resolve_review_queue_message!(reviewable)
        return if !defined?(::Chat::Message) || !SiteSetting.chat_enabled

        continuation = reviewable.payload["continuation"]
        if continuation&.dig("chat_message_id") && !continuation["queue_only_chat"]
          resolve_inline_message!(reviewable, continuation["chat_message_id"])
          return
        end

        source = ::Chat::Message.find_by(id: reviewable.payload["chat_message_id"])
        channel = source&.chat_channel
        user = source&.user
        tool_action = reviewable.target
        return if !channel || !user&.human? || !tool_action

        queue_only = reviewable.payload["queue_only_chat"]
        return if !channel.direct_message_channel? && !(queue_only && channel.read_restricted?)

        messages =
          ::Chat::Message.where(
            chat_channel_id: channel.id,
            thread_id: source_thread_ids(source),
            user_id: [tool_action.bot_user_id, tool_action.ai_agent&.user_id].compact,
            created_at: reviewable.created_at..,
          )
        if queue_only
          resolve_queue_notice!(reviewable, messages)
          return
        end

        context = DiscourseAi::Agents::BotContext.new(user:, channel_id: channel.id)
        return if !DiscourseAi::Agents::Tools::FindCategory.private_conversation?(context)

        reviewer = decision_reviewer(reviewable)
        return if !reviewer

        action_id = build_action_id("approve", reviewable.id)
        message =
          messages
            .where("blocks @> ?::jsonb", [{ elements: [{ action_id: }] }].to_json)
            .order(:id)
            .first
        return if !message

        message.with_lock do
          if !message.deleted_at && contains_action?(message, action_id)
            resolve_message!(
              message,
              I18n.t(
                "discourse_ai.ai_bot.chat_tool_approval.#{reviewable.status}",
                username: reviewer.username,
              ),
            )
          end
        end
      end

      def self.resolve_inline_message!(reviewable, message_id)
        return if !SiteSetting.chat_enabled || !(reviewable.approved? || reviewable.rejected?)
        return if reviewable.payload.dig("continuation", "chat_message_id") != message_id
        return if reviewable.payload.dig("continuation", "queue_only_chat")

        tool_action = reviewable.target
        return if !tool_action

        message = ::Chat::Message.find_by(id: message_id)
        channel = message&.chat_channel
        return if !channel&.direct_message_channel?
        if ![tool_action.bot_user_id, tool_action.ai_agent&.user_id].include?(message.user_id)
          return
        end
        if (source_id = reviewable.payload["chat_message_id"])
          source = ::Chat::Message.find_by(id: source_id)
          return if !source || !matches_source?(message, source:)
        end

        action = reviewable.approved? ? "approve" : "reject"
        message.with_lock(requires_new: true) do
          if message.deleted_at ||
               !contains_action?(message, build_action_id(action, reviewable.id))
            next
          end

          audience = reviewable.payload.dig("approval_audience", "member_ids")
          if audience && (channel.allowed_user_ids - audience).present?
            message.message =
              I18n.t("discourse_ai.ai_bot.chat_tool_approval.notice_#{reviewable.status}")
            message.blocks = nil
            message.cook
            message.save!
            ::Chat::Publisher.publish_edit!(channel, message.reload)
            next
          end

          reviewer = decision_reviewer(reviewable)
          status_text =
            if reviewer
              I18n.t(
                "discourse_ai.ai_bot.chat_tool_approval.#{reviewable.status}",
                username: reviewer.username,
              )
            else
              I18n.t("discourse_ai.ai_bot.chat_tool_approval.notice_#{reviewable.status}")
            end
          resolve_message!(
            message,
            status_text,
            title: (reviewable.approval_resolved_title if reviewable.approved?),
          )
        end
      end
      private_class_method :resolve_inline_message!

      def self.decision_reviewer(reviewable)
        reviewable
          .reviewable_histories
          .transitioned
          .where(status: reviewable.status)
          .last
          &.created_by
      end
      private_class_method :decision_reviewer

      def self.resolve_queue_notice!(reviewable, messages)
        notice_ids =
          ::Chat::MessageCustomField.where(
            name: QUEUE_NOTICE_FIELD,
            value: reviewable.id.to_s,
          ).select(:message_id)
        notice = messages.where(id: notice_ids).order(:id).first
        return if !notice

        notice.with_lock do
          if !notice.deleted_at && notice.custom_fields.delete(QUEUE_NOTICE_FIELD)
            notice.message =
              I18n.t("discourse_ai.ai_bot.chat_tool_approval.notice_#{reviewable.status}")
            notice.blocks = nil
            notice.cook
            notice.save!
            notice.save_custom_fields
            DB.after_commit { ::Chat::Publisher.publish_edit!(notice.chat_channel, notice.reload) }
          end
        end
      end

      def self.resolve_message!(message, status_text, title: nil)
        return if message.blank?

        if (card = message.blocks&.find { |block| block["type"] == "confirmation" })
          card["title"] = title if title
          card.delete("error")
          card["status"] = status_text
          card["elements"] = []
        else
          message.message = "#{message.message}\n\n#{status_text}"
          message.blocks = nil
        end
        message.cook
        message.save!
        ::Chat::Publisher.publish_edit!(message.chat_channel, message.reload)
      end

      # Keeps the buttons in place (so a permitted moderator can retry) but
      # surfaces why the action could not be completed.
      def self.append_error!(message, status_text)
        return if message.blank?

        if (card = message.blocks&.find { |block| block["type"] == "confirmation" })
          card["error"] = status_text
        else
          message.message = "#{message.message}\n\n#{status_text}"
        end
        message.cook
        message.save!
        ::Chat::Publisher.publish_edit!(message.chat_channel, message.reload)
      end
    end
  end
end
