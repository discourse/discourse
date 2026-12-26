# frozen_string_literal: true

module PageObjects
  module Components
    class AdminAboutConfigAreaContactInformationCard < PageObjects::Components::Base
      def community_owner_input
        form.field("community_owner")
      end

      def contact_email_input
        form.field("contact_email")
      end

      def contact_url_input
        form.field("contact_url")
      end

      def site_contact_user_selector
        PageObjects::Components::SelectKit.new(
          ".admin-settings-form__card[data-group='contact'] .user-chooser",
        )
      end

      def site_contact_group_selector
        PageObjects::Components::SelectKit.new(
          ".admin-settings-form__card[data-group='contact'] .group-chooser",
        )
      end

      def form
        PageObjects::Components::FormKit.new(".admin-settings-form")
      end
    end
  end
end
