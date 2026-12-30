# frozen_string_literal: true

module DiscourseSolved
  module BasicCategorySerializerExtension
    # Strip stale legacy solved keys, then re-add the enable_accepted_answers
    # deprecation shim for themes, list/site payloads, and webhooks when enabled.
    def custom_fields
      fields = super
      fields = fields.except(*DiscourseSolved::LEGACY_CATEGORY_CUSTOM_FIELDS) if fields.present?
      return fields if !SiteSetting.solved_enabled || !object.enable_accepted_answers?

      (fields || {}).merge(DiscourseSolved::ENABLE_ACCEPTED_ANSWERS_CUSTOM_FIELD => "true")
    end
  end
end
