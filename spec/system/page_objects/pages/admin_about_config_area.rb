# frozen_string_literal: true

module PageObjects
  module Pages
    class AdminAboutConfigArea < PageObjects::Pages::Base
      def visit
        page.visit("/admin/config/about")
      end

      def visit_organization
        page.visit("/admin/features/about-your-site/organization")
      end

      def select_locale(locale)
        selector = ".admin-config-area-about__locale-selector-dropdown"
        if SiteSetting.enable_new_select_controls
          PageObjects::Components::UiKit::DSelect.at("#{selector}.d-select").select(locale)
        else
          find("#{selector} option[value='#{locale}']").select_option
        end
      end

      def save_changes
        find(".d-floating-control-bar .btn-primary").click
      end

      def has_no_unsaved_changes?
        has_no_css?(".d-floating-control-bar")
      end

      def general_settings_section
        PageObjects::Components::AdminAboutConfigAreaGeneralSettingsCard.new
      end

      def translation_section
        PageObjects::Components::AdminAboutConfigAreaGeneralSettingsCard.new(translation: true)
      end

      def contact_information_section
        PageObjects::Components::AdminAboutConfigAreaContactInformationCard.new
      end

      def your_organization_section
        PageObjects::Components::AdminAboutConfigAreaYourOrganizationCard.new
      end

      def group_listing_section
        PageObjects::Components::AdminAboutConfigAreaGroupListingCard.new
      end

      def has_no_group_listing_section?
        has_no_css?(".admin-settings-form__card[data-group='team']")
      end

      def has_no_contact_information_section?
        has_no_css?(".admin-settings-form__card[data-group='contact']")
      end

      def has_no_your_organization_section?
        has_no_css?(".admin-settings-form__card[data-group='your_organization']")
      end

      def has_language_toolbar?
        has_css?(
          ".admin-settings-form__card[data-group='about'] .admin-config-area-about__locale-selector",
        )
      end

      def has_no_language_toolbar?
        has_no_css?(".admin-config-area-about__locale-selector")
      end

      def has_locale_description?
        has_css?(
          ".admin-config-area-about__locale-selector .form-kit__container-subtitle",
          text: "Only translatable About page fields are shown.",
        )
      end
    end
  end
end
