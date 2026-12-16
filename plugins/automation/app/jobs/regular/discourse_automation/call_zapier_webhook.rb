# frozen_string_literal: true

module Jobs
  module DiscourseAutomation
    class CallZapierWebhook < ::Jobs::Base
      def execute(args)
        RateLimiter.new(nil, "discourse_automation_call_zapier", 5, 30).performed!

        result =
          FinalDestination::HTTP.post(
            URI(args["webhook_url"]),
            JSON.generate(args["context"]),
            { "Accept" => "application/json", "Content-Type" => "application/json" },
          )

        if result.code.to_i != 200
          ::DiscourseAutomation::Logger.warn("Failed to call Zapier webhook: HTTP #{result.code}")
        end
      end
    end
  end
end
