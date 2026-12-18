# frozen_string_literal: true

module Jobs
  class RefreshAiTranslationProgressCache < ::Jobs::Scheduled
    every 30.minutes
    sidekiq_options queue: "low", retry: false
    cluster_concurrency 1

    def execute(_args)
      return unless DiscourseAi::Translation.enabled?
      return unless DiscourseAi::Translation::Progress.viewed_recently?

      DiscourseAi::Translation::Progress.refresh_all
    end
  end
end
