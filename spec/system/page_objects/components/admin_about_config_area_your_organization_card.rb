# frozen_string_literal: true

module PageObjects
  module Components
    class AdminAboutConfigAreaYourOrganizationCard < PageObjects::Components::Base
      def company_name_input
        form.field("company_name")
      end

      def company_url_input
        form.field("company_url")
      end

      def form
        PageObjects::Components::FormKit.new(".admin-settings-form")
      end
    end
  end
end
