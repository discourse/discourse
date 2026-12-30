# frozen_string_literal: true

module PageObjects
  module Pages
    class AdminFlagForm < PageObjects::Pages::Base
      def fill_in_name(name)
        form.field("name").fill_in(name)
        self
      end

      def fill_in_description(description)
        form.field("description").fill_in(description)
        self
      end

      def select_applies_to(applies_to)
        form.field("appliesTo").select(applies_to)
        self
      end

      def click_save
        form.submit
        expect(page).to have_no_css(".admin-config.flags.new")
        expect(page).to have_css(".admin-flag-item__name")
      end

      def form
        @form ||= PageObjects::Components::FormKit.new(".admin-flag-form .form-kit")
      end
    end
  end
end
