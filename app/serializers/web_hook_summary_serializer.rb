# frozen_string_literal: true

class WebHookSummarySerializer < ApplicationSerializer
  def attributes
    relationships = {
      event_type_ids: object.web_hook_event_types.map(&:id),
      category_ids: object.categories.map(&:id),
      tag_ids: object.tags.map(&:id),
      group_ids: object.groups.map(&:id),
    }
    {
      id: object.id,
      destination_origin: WebHookAdministration.destination_origin(object),
      destination_fingerprint: object.destination_fingerprint,
      content_type: WebHook.content_types[object.content_type],
      last_delivery_status:
        WebHook.last_delivery_statuses[
          (
            if object.active
              object.last_delivery_status
            else
              WebHook.last_delivery_statuses[:disabled]
            end
          )
        ]&.to_s,
      active: object.active,
      wildcard_web_hook: object.wildcard_web_hook,
      verify_certificate: object.verify_certificate,
      secret_configured: object.secret.present?,
      **relationships.transform_values { |ids| ids.first(100) },
      relationships_truncated: relationships.values.any? { |ids| ids.length > 100 },
    }
  end
end
