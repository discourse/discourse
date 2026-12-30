# frozen_string_literal: true

module Jobs
  class RefreshAiTranslationProgress < ::Jobs::Base
    sidekiq_options queue: "low", retry: false

    def execute(args)
      return unless DiscourseAi::Translation.enabled?

      target_type = args[:target_type]
      return if target_type && !DiscourseAi::Translation::Progress.supported_target?(target_type)

      DiscourseAi::Translation::Progress.refresh(target_type)
    end
  end
end
