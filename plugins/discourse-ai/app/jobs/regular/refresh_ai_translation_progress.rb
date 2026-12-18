# frozen_string_literal: true

module Jobs
  class RefreshAiTranslationProgress < ::Jobs::Base
    sidekiq_options queue: "low", retry: false

    def execute(args)
      return unless DiscourseAi::Translation.enabled?

      target_type = args[:target_type]
      if target_type.present?
        return unless DiscourseAi::Translation::Progress.supported_target?(target_type)

        DiscourseAi::Translation::Progress.refresh_detail(target_type)
      else
        DiscourseAi::Translation::Progress.refresh_overview
      end
    end
  end
end
