# frozen_string_literal: true

module DiscourseAi
  module AiBot
    class ConversationTitler
      FALLBACK_TITLE_LENGTH = 80
      AudienceChanged = Class.new(StandardError)

      SYSTEM_PROMPT = <<~TEXT.strip
        You are titlebot. Given a conversation, you will suggest a title.

        - You will never respond with anything but the suggested title.
        - You will always match the conversation language in your title suggestion.
        - Title will capture the essence of the conversation.
      TEXT

      def self.call(
        post,
        llm_model:,
        bot_user:,
        user:,
        vision: false,
        expected_title: nil,
        allow_reply: nil
      )
        new(post, llm_model:, bot_user:, user:, vision:, expected_title:, allow_reply:).call
      end

      def initialize(post, llm_model:, bot_user:, user:, vision:, expected_title:, allow_reply: nil)
        @post = post
        @llm_model = llm_model
        @bot_user = bot_user
        @user = user
        @vision = vision
        @expected_title = expected_title
        @allow_reply = allow_reply
      end

      def call
        new_title = generate_title
        PostCreator.with_topic_lock(@post.topic_id) do
          topic = Topic.find_by(id: @post.topic_id)
          first_post = topic&.first_post
          return if !first_post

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
          return if @expected_title && topic.title != @expected_title
          return if @allow_reply && !@allow_reply.call

          revised =
            Post.transaction(requires_new: true) do
              saved =
                PostRevisor.new(first_post, topic).revise!(
                  @bot_user,
                  { title: new_title },
                  bypass_rate_limiter: true,
                  defer_post_actions: true,
                )
              raise AudienceChanged if saved && @allow_reply && !@allow_reply.call
              saved
            end
          publish_title(topic) if revised
        end
      rescue AudienceChanged
        nil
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

      def publish_title(topic)
        audience =
          if @allow_reply
            @allow_reply.call(with_forum_audience: true)
          else
            ForumReplyAudience.find(topic.id)
          end
        return if !audience

        allowed_users = audience.user_ids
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
