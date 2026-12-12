# frozen_string_literal: true

class WebHookEventSummarySerializer < ApplicationSerializer
  def attributes
    {
      id: object.id,
      webhook_id: object.web_hook_id,
      status: object.status,
      duration_ms: object.duration.to_i,
      created_at: object.created_at&.iso8601,
      redelivering: object.redelivering_webhook_event.present?,
    }
  end
end
