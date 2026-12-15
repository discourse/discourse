# frozen_string_literal: true

module PageObjects
  module Modals
    class InstallTheme < PageObjects::Modals::Base
      MODAL_CLASS = ".admin-install-theme-modal"

      def modal
        find(MODAL_CLASS)
      end

      def popular_options
        all(".popular-theme-item")
      end

      def create_new_theme(name:, component: false)
        within(MODAL_CLASS) do
          find(".install-theme-item__create").click
          find(".install-theme-content__theme-name").fill_in(with: name)

          type_dropdown =
            if SiteSetting.enable_new_select_controls
              PageObjects::Components::UiKit::DSelect.at(".install-theme-content .d-select")
            else
              PageObjects::Components::SelectKit.new(".single-select")
            end
          expect(type_dropdown.value).to eq(component ? "components" : "themes")

          click_button(I18n.t("admin_js.admin.customize.theme.create"))
        end
      end

      def choose_remote_repository(url)
        within(MODAL_CLASS) do
          find(".install-theme-item__remote").click
          find(".install-theme-content .repo input").fill_in(with: url)
        end
        self
      end

      def select_placeholder_type(type)
        if SiteSetting.enable_new_select_controls
          PageObjects::Components::UiKit::DSelect.at(
            "#{MODAL_CLASS} .install-theme-content__placeholder-type .d-select",
          ).select_value(type)
          return self
        end

        PageObjects::Components::SelectKit.new(
          "#{MODAL_CLASS} .install-theme-content__placeholder-type .select-kit",
        ).select_row_by_value(type)
        self
      end

      def stage_private_theme
        within(MODAL_CLASS) { find(".create-placeholder").click }
      end

      def has_private_theme_actions_disabled?
        has_button?(I18n.t("admin_js.admin.customize.theme.install"), disabled: true) &&
          has_button?(I18n.t("admin_js.admin.customize.theme.create_placeholder"), disabled: true)
      end

      def has_private_theme_actions_enabled?
        has_button?(I18n.t("admin_js.admin.customize.theme.install"), disabled: false) &&
          has_button?(I18n.t("admin_js.admin.customize.theme.create_placeholder"), disabled: false)
      end
    end
  end
end
