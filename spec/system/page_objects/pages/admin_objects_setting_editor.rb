# frozen_string_literal: true

module PageObjects
  module Pages
    class AdminObjectsSettingEditor < PageObjects::Pages::Base
      def has_translation_key?(key)
        has_css?(".schema-setting-editor__translation-keys code", text: key)
      end

      def has_validation_error?
        has_css?(".schema-setting-editor__errors")
      end

      def manage_translations
        page.click_link(I18n.t("admin_js.admin.site_text.manage_translations"))
      end

      def visit_theme(theme, setting_name)
        page.visit "/admin/customize/themes/#{theme.id}/schema/#{setting_name}"
        self
      end

      def visit_setting(setting_name)
        page.visit "/admin/schema/#{setting_name}"
        self
      end

      def has_setting_field?(field_name, value)
        expect(input_field(field_name).value).to eq(value)
      end

      def has_setting_field_description?(field_name, description)
        expect(input_field_description(field_name)).to have_text(description)
      end

      def has_setting_field_label?(field_name, label)
        expect(input_field_label(field_name)).to have_text(label)
      end

      def click_link(name, child: false)
        find(
          ".schema-setting-editor__navigation .schema-setting-editor__tree-node#{child ? ".--child" : ".--parent"}",
          text: name,
        ).click

        self
      end

      def click_child_link(name)
        click_link(name, child: true)
      end

      def fill_in_field(field_name, value)
        input_field(field_name).fill_in(with: value)
        self
      end

      def type_in_field(field_name, value)
        input_field(field_name).send_keys(value)
        self
      end

      def add_object_in_root
        find(".schema-setting-editor__tree-add-button.--root").click
        self
      end

      def add_child_object
        find(".schema-setting-editor__tree-add-button.--child").click
        self
      end

      def select_categories(*categories)
        if SiteSetting.enable_new_select_controls
          selector =
            PageObjects::Components::UiKit::DSelect.at(
              '.schema-field[data-name="categories"] .d-select',
            )
          categories.each { |category| selector.select_value(category.id) }
          selector.close
          return self
        end

        selector =
          PageObjects::Components::SelectKit.new(
            '.schema-field[data-name="categories"] .select-kit',
          )
        selector.expand
        categories.each { |category| selector.select_row_by_value(category.id) }
        selector.collapse
        self
      end

      def save
        click_button(I18n.t("js.save"))
        self
      end

      def back
        find(".customize-show-schema__back").click
        self
      end

      private

      def input_field(field_name)
        page.find(".schema-field[data-name=\"#{field_name}\"] .schema-field__input input")
      end

      def input_field_label(field_name)
        page.find(".schema-field[data-name=\"#{field_name}\"] .schema-field__label")
      end

      def input_field_description(field_name)
        page.find(".schema-field[data-name=\"#{field_name}\"] .schema-field__input-description")
      end
    end
  end
end
