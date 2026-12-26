# frozen_string_literal: true

module PageObjects
  module Pages
    class AdminSiteSettings < PageObjects::Pages::Base
      def visit_filtered_plugin_setting(filter)
        visit(filter)
      end

      def visit(filter = nil)
        if filter.present?
          page.visit("/admin/all-settings?filter=#{filter}")
        else
          page.visit("/admin/all-settings")
        end
        self
      end

      def visit_category(category)
        visit("category:#{category}")
      end

      def setting_row_selector(setting_name)
        ".row.setting[data-setting='#{setting_name}']"
      end

      def select_list_values(setting_name, values)
        setting =
          PageObjects::Components::SelectKit.new(
            ".row.setting[data-setting='#{setting_name}'] .list-setting",
          )
        setting.expand
        values.each { |value| setting.select_row_by_value(value) }
        self
      end

      def remove_list_value(setting_name, value)
        selector = "#{setting_row_selector(setting_name)} .select-kit"
        PageObjects::Components::SelectKit.new(selector).expand
        find("#{selector} .selected-choice[data-value='#{value}']").click
        PageObjects::Components::SelectKit.new(selector).collapse
        self
      end

      def has_list_values?(setting_name, values)
        has_css?(
          "#{setting_row_selector(setting_name)} .select-kit-header[data-value='#{values.join(",")}']",
        )
      end

      def select_enum_value(setting_name, value)
        enum_setting(setting_name).select(value)
        self
      end

      def enum_setting(setting_name)
        PageObjects::Components::FormKitField.new(
          find_setting(setting_name).find("[data-name='#{setting_name}']"),
        )
      end

      def has_enum_value?(setting_name, value, text: nil)
        has_css?(
          "#{setting_row_selector(setting_name)} select option[value='#{value}']:checked",
          text:,
        )
      end

      # A settings row, or a field of a tab's simple form.
      def setting_selector(setting_name)
        ".row.setting[data-setting=\"#{setting_name}\"], .admin-settings-form [data-name=\"#{setting_name}\"]"
      end

      def has_setting?(setting_name)
        has_css?(setting_selector(setting_name))
      end

      def has_no_setting?(setting_name)
        has_no_css?(setting_selector(setting_name))
      end

      def find_setting(setting_name, overridden: false)
        find(".settings #{setting_row_selector(setting_name)}#{overridden ? ".overridden" : ""}")
      end

      def fill_setting(setting_name, value)
        setting = find_setting(setting_name)
        setting.fill_in(with: value)
      end

      def toggle_setting(setting_name, text = "")
        setting = find_setting(setting_name)
        setting.find(".form-kit__field span", text: text).click
        save_setting(setting)
      end

      def toggle_bool_setting(setting_name)
        setting = find_setting(setting_name)
        PageObjects::Components::FormKitField.new(setting.find(".form-kit__field")).toggle
        save_setting(setting)
      end

      def bool_setting_checkbox(setting_name)
        find_setting(setting_name).find(".form-kit__field input[type=checkbox]", visible: :all)
      end

      def secret_setting_input(setting_name)
        find_setting(setting_name).find(".form-kit__control-password")
      end

      def reveal_secret_setting(setting_name)
        setting = find_setting(setting_name)
        PageObjects::Components::FormKitField.new(setting.find(".form-kit__field")).toggle
        self
      end

      def submit_setting_with_keyboard(setting_name, value)
        input = find_setting(setting_name).find(".form-kit__field input")
        input.fill_in(with: value)
        input.send_keys(:enter)
      end

      def change_number_setting(setting_name, value, save_changes = true)
        setting = find_setting(setting_name)
        setting.fill_in(with: value)
        save_setting(setting) if save_changes
      end

      def select_from_emoji_list(setting_name, text = "", save_changes = true)
        setting = find(".settings .row.setting[data-setting='#{setting_name}']")
        setting.find(".value-list > .value button").click
        find(".emoji-picker .emoji[title='#{text}']").click
        save_setting(setting) if save_changes
      end

      def save_setting(setting)
        setting = find_setting(setting) if setting.is_a?(String)
        setting.find(".setting-controls .btn-success").click
        self
      end

      def has_overridden_setting?(setting_name, value: nil)
        setting_field = find_setting(setting_name, overridden: true)
        return setting_field.find(".form-kit__field input").value == value.to_s if value
        true
      end

      def has_overridden_topic_setting?(setting_name, value: nil)
        setting_field = find_setting(setting_name, overridden: true)
        return true if !value
        # TODO (select-kit-replacement-cleanup): Keep only the new control once rollout completes.
        if setting_field.has_css?(".d-select", wait: 0)
          return setting_field.has_css?(".d-select[data-value='#{value}']")
        end
        setting_field.find(".selected-name")["data-value"] == value.to_s
      end

      def has_no_overridden_setting?(setting_name)
        find_setting(setting_name, overridden: false)
      end

      def values_in_list(setting_name)
        vals = []
        setting = find(".settings .row.setting[data-setting='#{setting_name}']")
        setting.all(:css, ".values .value .value-input span").map { |e| vals << e.text }
        vals
      end

      def filter_controls
        PageObjects::Components::DFilterControls.new(".admin-site-settings-filter-controls")
      end

      def type_in_search(input)
        find(".admin-site-settings-filter-controls .d-filter-controls__input").send_keys(input)
        self
      end

      def clear_search
        filter_controls.click_reset_button
        self
      end

      def show_only_overridden
        filter_controls.select_dropdown_value("overridden")
        self
      end

      def show_all
        filter_controls.select_all_dropdown_option
        self
      end

      def has_search_result?(setting)
        has_css?("div[data-setting='#{setting}']")
      end

      def has_no_search_result?(setting)
        has_no_css?("div[data-setting='#{setting}']")
      end

      def has_n_results?(count)
        has_css?(".settings .row.setting", count: count)
      end

      def has_greater_than_n_results?(count)
        assert_selector(".settings .row.setting", minimum: count)
      end

      def error_message(setting_name)
        setting = find_setting(setting_name)
        setting.find(".validation-error").text
      end

      def has_theme_warning?(setting_name, theme_name, theme_id)
        find_setting(setting_name).find(".setting-theme-warning__text").has_text?(theme_name) &&
          find_setting(setting_name).find(".setting-theme-warning__text").has_link?(
            href: "/admin/features/themes/themes/#{theme_id}",
          )
      end

      def has_upcoming_change_default_warning?(setting_name, old_default:, new_default:)
        find_setting(setting_name).find(".setting-upcoming-change-warning__text").has_text?(
          "The default for this setting has changed from #{old_default} to #{new_default}",
        ) &&
          find_setting(setting_name).find(".setting-upcoming-change-warning__text").has_link?(
            href: "/admin/config/upcoming-changes?changeNamesFilter=enable_upload_debug_mode",
          )
      end

      def has_disabled_input?(setting_name)
        find_setting(setting_name).has_css?("input[disabled]", visible: :all)
      end

      def has_visible_reorder_buttons?(setting_name)
        has_css?("#{setting_row_selector(setting_name)} .shift-up-value-btn", visible: :visible) &&
          has_css?("#{setting_row_selector(setting_name)} .shift-down-value-btn", visible: :visible)
      end

      def has_hidden_reorder_buttons?(setting_name)
        has_css?("#{setting_row_selector(setting_name)} .shift-up-value-btn", visible: :hidden) &&
          has_css?("#{setting_row_selector(setting_name)} .shift-down-value-btn", visible: :hidden)
      end

      # Methods for when the enable_new_reordering_controls upcoming change is
      # enabled. The two predicates above keep main's arrow-button behaviour.
      #
      # TODO (ui-kit-reorderable-list-cleanup) fold these over them once the
      # change ships.
      def has_reorder_handle?(setting_name)
        has_css?("#{setting_row_selector(setting_name)} .d-reorderable-list__handle")
      end

      def open_reorder_menu(setting_name)
        find(
          "#{setting_row_selector(setting_name)} .d-reorderable-list__handle",
          match: :first,
        ).click
        has_css?(".d-reorderable-list__move-item")
        self
      end

      def move_list_value_to_top(setting_name, value)
        PageObjects::Components::ReorderableList.new(
          "#{setting_row_selector(setting_name)} .value[data-reorderable-key='#{value}']",
        ).move(:top)
        self
      end

      def has_list_values_in_order?(setting_name, values)
        list = "#{setting_row_selector(setting_name)} .values"
        has_css?("#{list} .value", count: values.size) &&
          values.each_with_index.all? do |value, index|
            has_css?("#{list} .value:nth-child(#{index + 1})[data-reorderable-key='#{value}']")
          end
      end

      def category_setting(setting_name)
        row = setting_row_selector(setting_name)
        if find("#{row} :is(.category-chooser, .d-select-category)").matches_css?(
             ".d-select",
             wait: 0,
           )
          PageObjects::Components::UiKit::DSelect.at("#{row} .d-select-category")
        else
          PageObjects::Components::SelectKit.new("#{row} .category-chooser")
        end
      end

      def group_setting(setting_name)
        PageObjects::Components::SelectKit.new("#{setting_row_selector(setting_name)} .combo-box")
      end

      # A DSelect driver under the new select controls, a select-kit one otherwise.
      def tag_list_setting(setting_name)
        row = setting_row_selector(setting_name)
        if find("#{row} :is(.tag-chooser, .d-select-tag)").matches_css?(".d-select", wait: 0)
          PageObjects::Components::UiKit::DSelect.at("#{row} .d-select-tag")
        else
          PageObjects::Components::SelectKit.new("#{row} .tag-chooser")
        end
      end

      def has_tags_in_setting?(setting_name, tags)
        tag_chooser = tag_list_setting(setting_name)
        if tag_chooser.is_a?(PageObjects::Components::UiKit::DSelect)
          return tag_chooser.has_name?(*tags.map(&:name))
        end

        tag_names = tags.map(&:name).sort
        selected_names = tag_chooser.value&.split(",")&.sort || []
        tag_names == selected_names
      end
    end
  end
end
