# frozen_string_literal: true

module PageObjects
  module Pages
    class GroupForm < PageObjects::Pages::Base
      def add_automatic_email_domain(domain)
        selector = ".group-form-automatic-membership-automatic"

        # TODO (select-kit-replacement-cleanup): Drop the old control after rollout.
        if SiteSetting.enable_new_select_controls
          select = PageObjects::Components::UiKit::DSelect.at(selector)
          select.open
          select.search(domain)
          page.find(select.in_panel("[role='option'].--create")).click
          select.close
        else
          select_kit = PageObjects::Components::SelectKit.new(selector)
          select_kit.expand
          select_kit.search(domain)
          select_kit.select_row_by_value(domain)
        end
        self
      end

      def click_save
        page.find(".group-form-save").click
        self
      end
    end
  end
end
