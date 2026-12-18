# frozen_string_literal: true

module Jobs
  class RefreshAiTranslationProgressCache < ::Jobs::Scheduled
    every 30.minutes
    sidekiq_options queue: "low", retry: false
    cluster_concurrency 1

    def execute(_args)
      return unless DiscourseAi::Translation.enabled?

      progress = DiscourseAi::Translation::Progress
      refresh_now =
        progress.viewed_recently? || (progress.interest_recent? && progress.slow_refresh_due?)
      return unless refresh_now

      progress.refresh_all
    end
  end
end
