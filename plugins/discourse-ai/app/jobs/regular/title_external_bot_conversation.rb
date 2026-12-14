# frozen_string_literal: true

module Jobs
  class TitleExternalBotConversation < ::Jobs::Base
    def self.enqueue_for(post)
      return if !title_agent(post)

      Jobs.enqueue(
        :title_external_bot_conversation,
        post_id: post.id,
        expected_title: post.topic.title,
      )
    end

    def self.title_agent(post)
      topic = post.topic
      if !SiteSetting.ai_bot_enabled || !topic&.private_message? ||
           post.post_type != Post.types[:regular] || post.post_number <= 1 ||
           DiscourseAi::AiBot::Playground.is_bot_user_id?(topic.user_id)
        return
      end
      return if topic.custom_fields[DiscourseAi::AiBot::TOPIC_AI_BOT_PM_FIELD] != "t"
      placeholder =
        I18n.t("discourse_ai.ai_bot.default_pm_prefix", locale: topic.user&.effective_locale)
      return if topic.title != placeholder

      agent_id = topic.custom_fields[DiscourseAi::AiBot::TOPIC_AI_AGENT_ID_FIELD]
      return if agent_id.blank?

      agent =
        AiAgent.find_by(id: agent_id, external_bot: true, enabled: true, user_id: post.user_id)
      return if !agent&.title_llm_model_id || !agent.interactive_speaker?
      if topic
           .posts
           .with_deleted
           .where(user_id: post.user_id, post_type: Post.types[:regular])
           .where("post_number < ?", post.post_number)
           .exists?
        return
      end
      return if topic.first_post&.revisions&.any? { |r| r.modifications.key?("title") }

      agent
    end

    def execute(args)
      post = Post.includes(:topic).find_by(id: args[:post_id])
      return if !post&.topic || post.topic.title != args[:expected_title]

      model = self.class.title_agent(post)&.title_llm_model
      return if !model

      DiscourseAi::AiBot::ConversationTitler.call(
        post,
        llm_model: model,
        bot_user: post.user,
        user: post.topic.user,
        expected_title: args[:expected_title],
      )
    end
  end
end
