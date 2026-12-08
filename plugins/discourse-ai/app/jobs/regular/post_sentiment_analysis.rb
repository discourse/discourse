# frozen_string_literal: true

module Jobs
  class PostSentimentAnalysis < ::Jobs::Base
    sidekiq_options queue: "low"

    def execute(args)
      return unless DiscourseAi::Sentiment::PostClassification.any_enabled?
      return if (post_id = args[:post_id]).blank?

      post = Post.find_by(id: post_id, post_type: Post.types[:regular])
      return if post&.raw.blank? || post.topic.nil? || post.topic.private_message?

      DiscourseAi::Sentiment::PostClassification.new.classify!(post)
    end
  end
end
