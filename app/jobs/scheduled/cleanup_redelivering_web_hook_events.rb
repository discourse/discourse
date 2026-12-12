# frozen_string_literal: true

module Jobs
  class CleanupRedeliveringWebHookEvents < ::Jobs::Scheduled
    every 1.hour

    sidekiq_options queue: "low"

    def execute(args)
      RedeliveringWebhookEvent.discardable_before(
        RedeliveringWebhookEvent::APPROVAL_MAX_AGE.ago,
      ).delete_all
    end
  end
end
