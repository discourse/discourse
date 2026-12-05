# frozen_string_literal: true

module PageObjects
  module Pages
    class Automation < PageObjects::Pages::Base
      def visit(automation)
        super("/admin/plugins/automation/automation/#{automation.id}")
        self
      end

      def back_to_list
        form.find(".back-button").click
      end

      def set_name(name)
        form.find('input[name="automation-name"]').set(name)
        self
      end

      def has_error?(message)
        form.has_content?(message)
      end

      def has_name?(name)
        form.find_field("automation-name", with: name)
      end

      def set_triggerables(triggerable)
        # TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout.
        if SiteSetting.enable_new_select_controls
          PageObjects::Components::UiKit::DSelect.at(".triggerables").open.select_value(triggerable)
        else
          select_kit = PageObjects::Components::SelectKit.new(".triggerables")
          select_kit.expand
          select_kit.select_row_by_value(triggerable)
        end
        self
      end

      # TODO (select-kit-replacement-cleanup): Remove the legacy branches after rollout.
      def set_badge(badge)
        if SiteSetting.enable_new_select_controls
          PageObjects::Components::UiKit::DSelect
            .at(".fields-section .field:not(.group-field) .d-select")
            .open
            .select_value(badge.id)
        else
          select_kit = PageObjects::Components::SelectKit.new(".fields-section .combo-box")
          select_kit.expand
          select_kit.select_row_by_name(badge.name)
        end
        self
      end

      def set_group(group)
        if SiteSetting.enable_new_select_controls
          PageObjects::Components::UiKit::DSelect
            .at(".fields-section .group-field .d-select")
            .open
            .select_value(group.id)
        else
          select_kit = PageObjects::Components::SelectKit.new(".group-chooser")
          select_kit.expand
          select_kit.select_row_by_name(group.name)
        end
        self
      end

      def update
        form.find(".update-automation:not([disabled])").click
        self
      end

      def enabled_toggle
        PageObjects::Components::DToggleSwitch.new(".d-toggle-switch .d-toggle-switch__checkbox")
      end

      def form
        @form ||= find(".discourse-automation-edit")
      end
    end
  end
end
