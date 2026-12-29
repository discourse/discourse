# frozen_string_literal: true

module Documentation
  module Policy
    class CanEditIndex < Service::PolicyBase
      def call
        guardian.is_admin? && guardian.can_see?(context.category)
      end

      def reason
        I18n.t("documentation.errors.index_admin_required")
      end
    end
  end
end
