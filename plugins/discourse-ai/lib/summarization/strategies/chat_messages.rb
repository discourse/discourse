# frozen_string_literal: true

module DiscourseAi
  module Summarization
    module Strategies
      class ChatMessages < Base
        MAX_MESSAGES = 500
        DAILY_MESSAGE_THRESHOLD = 50

        # No point showing the summarize button for a few or zero messages,
        # but if there are > 1 days of messages then we can show it.
        def self.eligible?(channel, today:)
          messages = summarizable_messages(channel)
          # A range keeps the channel ID in the sort order so the global
          # created_at index can't satisfy it.
          oldest =
            messages
              .unscope(where: :chat_channel_id)
              .where("chat_messages.chat_channel_id BETWEEN :id AND :id", id: channel.id)
              .order(:chat_channel_id, :created_at)
              .pick(:created_at)
          return false unless oldest

          messages.where("chat_messages.created_at > ?", oldest + 24.hours).exists? ||
            messages
              .where(created_at: today...(today + 1.day))
              .offset(DAILY_MESSAGE_THRESHOLD)
              .exists?
        end

        def self.summarizable_messages(channel)
          channel.chat_messages.excluding_deleted_threads.joins(:user).where.not(message: "")
        end

        def type
          AiSummary.summary_types[:complete]
        end

        def highest_target_number
          nil # We don't persist so we can return nil.
        end

        def resource_url
          nil
        end

        def initialize(target, since = nil, after_message_id: nil)
          super(target)
          @since = since
          @after_message_id = after_message_id
        end

        def targets_data
          return @targets_data if defined?(@targets_data)

          relation = self.class.summarizable_messages(target).left_joins(:thread)

          if after_message_id.present?
            relation = relation.where("chat_messages.id > ?", after_message_id).order(id: :desc)
          else
            relation =
              relation.where("chat_messages.created_at > ?", since.hours.ago).order(
                created_at: :desc,
                id: :desc,
              )
          end

          include_name = SiteSetting.enable_names && !SiteSetting.prioritize_username_in_ux
          columns = %w[
            chat_messages.id
            users.username
            chat_messages.message
            chat_messages.updated_at
            chat_threads.title
          ]
          columns << "users.name" if include_name

          rows = relation.limit(MAX_MESSAGES).pluck(*columns).reverse

          @targets_data =
            rows.map do |id, username, message, updated_at, thread_title, name|
              poster = (include_name && name.presence) || username
              {
                id: id,
                poster: poster,
                text: message,
                last_version_at: updated_at,
                thread_title: thread_title,
              }
            end
        end

        def format_item(item)
          if item[:thread_title].present?
            "#{item[:poster]} (in thread \"#{item[:thread_title]}\"): #{item[:text]}\n"
          else
            "#{item[:poster]}: #{item[:text]}\n"
          end
        end

        def as_llm_messages(contents)
          content_title = target.name
          input = contents.map { |item| format_item(item) }.join

          [{ type: :user, content: <<~TEXT.strip }]
            #{content_title.present? ? "These messages come from a chat channel called #{content_title}.\n" : ""}
            Here are the chat messages, inside <input></input> XML tags:

            <input>
              #{input}
            </input>

            Generate a concise, coherent summary of the chat messages above.
            Maintain the original language.
          TEXT
        end

        private

        attr_reader :since, :after_message_id
      end
    end
  end
end
