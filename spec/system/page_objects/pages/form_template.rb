# frozen_string_literal: true

module PageObjects
  module Pages
    class FormTemplate < PageObjects::Pages::Base
      def visit
        page.visit("/admin/customize/form-templates")
        self
      end

      def visit_new
        page.visit("/admin/customize/form-templates/new")
        self
      end

      def visit_edit(template)
        page.visit("/admin/customize/form-templates/#{template.id}")
        self
      end

      # Form Template Index
      def has_form_template_table?
        page.has_selector?("table.form-templates__table")
      end

      def click_view_form_template(name: nil)
        find(".form-templates__table tbody tr", text: name, match: :first).find(
          ".btn-view-template",
        ).click
      end

      def click_edit_from_view_modal
        find(".customize-form-template-view-modal .d-modal__footer .btn-primary").click
      end

      def has_preview_label?(text)
        has_css?(
          ".customize-form-template-view-modal .form-template-field__label",
          exact_text: text,
        )
      end

      def has_no_preview_label?(text)
        has_no_css?(
          ".customize-form-template-view-modal .form-template-field__label",
          exact_text: text,
        )
      end

      def click_toggle_preview
        find(".d-toggle-switch .d-toggle-switch__checkbox-slider", visible: false).click
        self
      end

      def has_form_template?(name)
        has_css?(".form-templates__table tbody tr td", text: name)
      end

      def has_no_form_template?(name)
        has_no_css?(".form-templates__table tbody tr td", text: name)
      end

      def has_category_in_template_row?(category_name)
        find(
          ".form-templates__table .categories .badge-category__name",
          text: category_name,
        ).present?
      end

      def has_template_structure?(structure)
        find("code", text: structure).present?
      end

      # Form Template new/edit form related
      def type_in_template_name(input)
        find(".form-templates__form-name-input").fill_in(with: input)
        self
      end

      def click_save_button
        find(".form-templates__form .footer-buttons .btn-primary:enabled", visible: :all).click
      end

      def click_quick_insert(field_type)
        find(".form-templates__form .quick-insert-#{field_type}").click
      end

      def click_validations_button
        find(".form-templates__validations-modal-button").click
      end

      def click_preview_button
        find(".form-templates__preview-button:enabled").click
      end

      def has_input_field?(type)
        find(".form-template-field__#{type}", visible: :all).present?
      end

      def has_input_field_with_name?(type, name)
        if type == "tag-chooser"
          # currently the tag chooser is rendered as a multi-select element
          find(".form-template-field__multi-select[name=#{name}]", visible: :all).present?
        elsif type == "upload"
          find(".form-template-field__#{type}[id=#{name}-uploader]", visible: :all).present?
        else
          find(".form-template-field__#{type}[name=#{name}]", visible: :all).present?
        end
      end

      def has_tag_chooser_tag?(tag)
        display_value = tag.name.tr("-", " ").upcase
        find("option[value='#{display_value}']", visible: :all).present?
      end

      def has_preview_modal?
        find(".form-template-form-preview-modal").present?
      end

      def has_no_preview_modal?
        has_no_css?(".form-template-form-preview-modal")
      end

      def has_validations_modal?
        find(".admin-form-template-validation-options-modal").present?
      end

      def has_name_value?(name)
        find(".form-templates__form-name-input").value == name
      end

      def has_save_button_with_state?(disabled:)
        find_button("Save", disabled:)
      end

      def has_preview_button_with_state?(disabled:)
        find_button("Preview", disabled:)
      end

      def has_no_localizations_section?
        has_no_css?(".form-templates__localizations")
      end

      def has_source_locale?(locale)
        has_css?("#form-template-source-locale option[value='#{locale}']:checked", visible: :all)
      end

      def has_unknown_source_locale?
        source_locale.has_no_value?
      end

      def select_source_locale(locale)
        source_locale.select(locale)
      end

      def click_add_localization
        find(".form-templates__add-localization").click
      end

      def select_new_localization_locale(locale)
        select =
          find(
            "#{localization_row_selector(PageObjects::Components::DNativeSelect::NO_VALUE_OPTION)} select",
          )
        PageObjects::Components::DNativeSelect.new(select).select(locale)
      end

      def click_remove_localization_for_locale(locale)
        find(localization_row_selector(locale)).find(".form-templates__localization-remove").click
      end

      def fill_in_localization(locale, text)
        find(localization_row_selector(locale)).find("textarea").fill_in(with: text)
      end

      def type_in_localization(locale, text)
        find(localization_row_selector(locale)).find("textarea").send_keys(text)
      end

      def has_focused_localization_text?(locale)
        has_css?("#{localization_row_selector(locale)} textarea:focus")
      end

      def has_localization_text?(locale, text)
        has_css?("#{localization_row_selector(locale)} textarea") do |input|
          input.value.include?(text)
        end
      end

      def has_localization_error?(locale)
        has_css?("#{localization_row_selector(locale)} .alert-error")
      end

      def has_no_localization_row?(locale)
        has_no_css?(localization_row_selector(locale))
      end

      private

      def source_locale
        PageObjects::Components::DNativeSelect.new("#form-template-source-locale")
      end

      def localization_row_selector(locale)
        ".form-templates__localization-row:has(option[value='#{locale}']:checked)"
      end
    end
  end
end
