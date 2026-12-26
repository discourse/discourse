# frozen_string_literal: true

module DiscourseAi
  module AiBot
    class ConversationTitler
      FALLBACK_TITLE_LENGTH = 80

      SYSTEM_PROMPT = <<~TEXT.strip
        You are titlebot. Given a conversation, you will suggest a title.

        - You will never respond with anything but the suggested title.
        - You will always match the conversation language in your title suggestion.
        - Title will capture the essence of the conversation.
      TEXT

      def self.call(post, llm_model:, bot_user:, user:, vision: false, expected_title: nil)
        new(post, llm_model:, bot_user:, user:, vision:, expected_title:).call
      end

      def initialize(post, llm_model:, bot_user:, user:, vision:, expected_title:)
        @post = post
        @llm_model = llm_model
        @bot_user = bot_user
        @user = user
        @vision = vision
        @expected_title = expected_title
      end

      def call
        new_title = generate_title
        first_post = @post.topic.first_post

        if new_title.blank?
          new_title =
            PrettyText.excerpt(
              first_post.cooked,
              FALLBACK_TITLE_LENGTH,
              strip_links: true,
              text_entities: true,
            )
        end
        return if new_title.blank?

        new_title = new_title.truncate(SiteSetting.max_topic_title_length, separator: /\s/)
        return if @expected_title && @post.topic.reload.title != @expected_title

        revised =
          PostRevisor.new(first_post, @post.topic).revise!(
            @bot_user,
            { title: new_title },
            bypass_rate_limiter: true,
          )
        publish_title if revised
      rescue StandardError => e
        Discourse.warn_exception(e, message: "Discourse AI: Unable to generate title")
      end

      private

      def generate_title
        prompt =
          DiscourseAi::Completions::Prompt.new(
            SYSTEM_PROMPT,
            messages: [type: :user, content: instruction],
            topic_id: @post.topic_id,
          )

        title =
          DiscourseAi::Completions::Llm.text_from_response(
            DiscourseAi::Completions::Llm.proxy(@llm_model).generate(
              prompt,
              user: @user,
              feature_name: "bot_title",
            ),
          )
        title.to_s.strip.split("\n").last.to_s.delete_prefix('"').delete_suffix('"')
      end

      def instruction
        <<~TEXT.strip
          Given the following conversation:

          {{{
          #{conversation}
          }}}

          Reply only with a title that is 7 words or less.
        TEXT
      end

      # Tool calls and bot usernames in the raw context confuse the model.
      def conversation
        messages =
          DiscourseAi::Completions::PromptMessagesBuilder.messages_from_post(
            @post,
            max_posts: 5,
            bot_usernames:,
            include_image_uploads: @vision,
            include_document_uploads: @llm_model.allowed_attachment_types.present?,
            allowed_attachment_types: @llm_model.allowed_attachment_types,
          )

        messages.each_with_object(+"") do |context, text|
          if context[:type] == :user
            text << "User said:\n#{context[:content]}\n\n"
          elsif context[:type] == :model
            text << "Model said:\n#{context[:content]}\n\n"
          end
        end
      end

      def publish_title
        topic = @post.topic
        allowed_users = topic.topic_allowed_users.pluck(:user_id)
        MessageBus.publish(
          "/discourse-ai/ai-bot/topic/#{topic.id}",
          { title: topic.title },
          user_ids: allowed_users,
        )
        MessageBus.publish(
          "/discourse-ai/ai-bot/topic-titles",
          { title: topic.title, topic_id: topic.id },
          user_ids: allowed_users,
        )
      end

      def bot_usernames
        User.where(id: EntryPoint.historical_bot_user_ids).pluck(:username) | [@bot_user.username]
      end
    end
  end
end
