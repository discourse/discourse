# frozen_string_literal: true

module PageObjects
  module Pages
    class AdminUpcomingChanges < PageObjects::Pages::Base
      def visit
        page.visit("/admin/config/upcoming-changes")
      end

      def change_item(setting_name)
        PageObjects::Components::AdminUpcomingChangeItem.new(setting_name)
      end

      def has_change?(setting_name, description: nil)
        description ||= SiteSettings::LabelFormatter.description(setting_name)
        change_item(setting_name).exists?
        change_item(setting_name).has_text?(description)
        change_item(setting_name).has_text?(
          SiteSettings::LabelFormatter.humanized_name(setting_name),
        )
      end

      def has_no_change?(setting_name)
        change_item(setting_name).does_not_exist?
      end

      def filter_controls
        PageObjects::Components::DFilterControls.new(
          ".admin-feature-tab",
          has_multiple_dropdowns: true,
        )
      end

      def has_enabled_for_success_toast?(
        enabled_for,
        translation_args: {},
        locale: SiteSetting.default_locale
      )
        enabled_for = "eligible_users" if enabled_for == "everyone"
        enabled_for_text =
          if enabled_for == "specific_groups_with_group_names"
            I18n.t(
              "admin_js.admin.upcoming_changes.enabled_for_options.#{enabled_for}",
              translation_args.merge(locale: locale),
            )
          else
            I18n.t(
              "admin_js.admin.upcoming_changes.enabled_for_options.#{enabled_for}",
              translation_args.merge(locale: locale),
            )
          end

        enabled_for_text = enabled_for_text.downcase if enabled_for == "eligible_users"

        enabled_for_success_text =
          I18n.t(
            "admin_js.admin.upcoming_changes.change_enabled_for_success",
            enabledFor: enabled_for_text,
            locale: locale,
          )

        page.has_content?(enabled_for_success_text)
      end

      def has_groups_updated_success_toast?
        page.has_content?(I18n.t("admin_js.admin.upcoming_changes.groups_updated"))
      end

      def has_disabled_success_toast?
        page.has_content?(I18n.t("admin_js.admin.upcoming_changes.change_disabled"))
      end
    end
  end
end
