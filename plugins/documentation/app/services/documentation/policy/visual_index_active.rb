# frozen_string_literal: true

module Documentation
  module Policy
    class VisualIndexActive < Service::PolicyBase
      def call
        SiteSetting.documentation_enabled && context.category.documentation_visual_index_active?
      end

      def reason
        I18n.t("documentation.errors.index_editor_unavailable")
      end
    end
  end
end
