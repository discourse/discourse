# frozen_string_literal: true

module DiscourseSolved
  module CategorySerializerExtension
    # Always strip legacy solved keys (even when solved is disabled) so stale
    # pre-migration rows do not surface on show/edit payloads or get echoed back
    # on save.
    def custom_fields
      fields = super
      return fields if fields.blank?

      fields.except(*DiscourseSolved::LEGACY_CATEGORY_CUSTOM_FIELDS)
    end
  end
end
