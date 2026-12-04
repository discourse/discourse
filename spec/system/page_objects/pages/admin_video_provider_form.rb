# frozen_string_literal: true

module PageObjects
  module Pages
    class AdminVideoProviderForm < PageObjects::Pages::Base
      def visit_new
        page.visit("/admin/config/video/new")
        self
      end

      def visit_edit(provider)
        page.visit("/admin/config/video/#{provider.id}")
        self
      end

      def field(name)
        form.field(name)
      end

      def has_setting?(name)
        form.has_field_with_name?(name)
      end

      def has_no_setting?(name)
        form.has_no_field_with_name?(name)
      end

      def save
        form.submit
        self
      end

      private

      def form
        PageObjects::Components::FormKit.new(".admin-video-provider-form .form-kit")
      end
    end
  end
end
