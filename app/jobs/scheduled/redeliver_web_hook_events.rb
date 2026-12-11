# frozen_string_literal: true

module Jobs
  class RedeliverWebHookEvents < ::Jobs::Scheduled
    every 1.minute

    sidekiq_options queue: "low"
    sidekiq_options retry: false

    REDELIVERED = "redelivered"
    REDELIVERY_FAILED = "redelivery_failed"
    LIMIT = 20

    def execute(_args)
      LIMIT.times do
        redelivery = RedeliveringWebhookEvent.claim_pending!
        break unless redelivery

        deliver(redelivery)
        sleep 2
      end
    end

    private

    def deliver(redelivery)
      event = redelivery.web_hook_event
      hook = event&.web_hook
      return unless hook

      if redelivery.approved_redelivery
        WebHookAdministration.deliver_approved_redelivery!(
          redelivery.approved_redelivery,
          hook,
          event,
        )
      else
        WebHookEmitter.new(hook, event).emit!(
          headers: MultiJson.load(event.headers),
          body: event.payload,
        )
      end

      publish_webhook_event(event, hook, REDELIVERED)
    rescue => error
      Discourse.warn_exception(error, message: "Error redelivering web_hook_event #{event&.id}")
      publish_webhook_event(event, hook, REDELIVERY_FAILED) if hook
    ensure
      redelivery.delete
    end

    def publish_webhook_event(web_hook_event, web_hook, type)
      MessageBus.publish(
        "/web_hook_events/#{web_hook.id}",
        {
          type: type,
          web_hook_event: AdminWebHookEventSerializer.new(web_hook_event, root: false).as_json,
        },
        group_ids: [Group::AUTO_GROUPS[:admins]],
      )
    end
  end
end
