# frozen_string_literal: true

module PageObjects
  module Components
    class AdminAboutConfigAreaGeneralSettingsCard < PageObjects::Components::Base
      # A language's translations are fields under `about_translation`.
      def initialize(translation: false)
        @prefix = translation ? "about_translation." : ""
      end

      def community_name_input
        form.field("#{@prefix}title")
      end

      def community_summary_input
        form.field("#{@prefix}site_description")
      end

      def community_description_editor
        form.field("#{@prefix}extended_site_description")
      end

      def community_title_input
        form.field("short_site_description")
      end

      def banner_image_uploader
        PageObjects::Components::UppyImageUploader.new(card.find(".file-uploader"))
      end

      def has_no_banner_image_field?
        form.has_no_field_with_name?("about_banner_image")
      end

      def has_no_community_title_field?
        form.has_no_field_with_name?("short_site_description")
      end

      def save_translation
        card.find(".admin-config-area-about__save-translation").click
      end

      def has_saved_successfully?
        PageObjects::Components::Toasts.new.has_success?(
          I18n.t("admin_js.admin.config_areas.about.toasts.saved"),
        )
      end

      def card
        find(".admin-settings-form__card[data-group='about']")
      end

      def form
        PageObjects::Components::FormKit.new(".admin-settings-form")
      end
    end
  end
end
