# frozen_string_literal: true

module PageObjects
  module Components
    class AdminAboutConfigAreaGroupListingCard < PageObjects::Components::Base
      def groups_input
        form.field("about_page_extra_groups")
      end

      def initial_members_input
        form.field("about_page_extra_groups_initial_members")
      end

      def order_input
        form.field("about_page_extra_groups_order")
      end

      def show_description_input
        form.field("about_page_extra_groups_show_description")
      end

      def hidden_groups_input
        form.field("about_page_hidden_groups")
      end

      def form
        PageObjects::Components::FormKit.new(".admin-settings-form")
      end
    end
  end
end
