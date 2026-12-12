# frozen_string_literal: true

module Jobs
  class FastTrackTopicGist < ::Jobs::Base
    sidekiq_options retry: false

    def execute(args)
      return if !SiteSetting.discourse_ai_enabled
      return if !SiteSetting.ai_summarization_enabled
      return if !SiteSetting.ai_summary_gists_enabled

      topic = Topic.find_by(id: args[:topic_id])
      return if topic.blank?

      summarizer = DiscourseAi::Summarization.topic_gist(topic, locale: args[:locale])
      return if summarizer.blank?

      gist = summarizer.existing_summary

      unless args[:force_regenerate]
        return if gist.present? && (!gist.outdated || gist.created_at >= 5.minutes.ago)
      end

      result = summarizer.summarize(Discourse.system_user)
      if result.outdated_reason == :busy && !args[:retried]
        Jobs.enqueue_in(1.minute, :fast_track_topic_gist, args.merge(retried: true))
      end
    end
  end
end
