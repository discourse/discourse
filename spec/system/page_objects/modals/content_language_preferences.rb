# frozen_string_literal: true

module PageObjects
  module Modals
    class ContentLanguagePreferences < PageObjects::Modals::Base
      MODAL_SELECTOR = ".content-language-preferences-modal"
      UNDERSTOOD_LANGUAGES = ".form-kit__field[data-name='understoodLanguages']"

      def initialize
        super(body_selector: "", modal_selector: MODAL_SELECTOR)
      end

      def has_understood_languages_login_prompt?
        has_css?(
          "#{full_modal_selector} " \
            ".content-language-preferences-modal__understood a[href='/login']",
        )
      end

      def has_logged_in_language_controls?
        body.has_css?(".form-kit__field[data-name='interfaceLanguage'] select") &&
          body.has_css?(
            "#{UNDERSTOOD_LANGUAGES} .multi-select, #{UNDERSTOOD_LANGUAGES} .d-select",
          ) && body.has_no_css?(".content-language-preferences-modal__understood")
      end

      def has_interface_language?(language)
        body.has_css?(
          ".form-kit__field[data-name='interfaceLanguage'] option:checked",
          text: language,
        )
      end

      def select_interface_language(language)
        body.find(".form-kit__field[data-name='interfaceLanguage'] select").select(language)
        self
      end

      def has_read_only_interface_language?(language)
        body.has_css?(".form-kit__field[data-name='interfaceLanguage'] select:disabled") &&
          body.has_css?(
            ".form-kit__field[data-name='interfaceLanguage'] option:checked",
            text: language,
          )
      end

      def has_understood_language_option?(locale)
        if understood_languages_d_select?
          d_select = understood_languages_d_select.open
          result = d_select.has_option_value?(locale)
          d_select.close
          return result
        end

        understood_languages_dropdown.expand
        result =
          has_css?(
            "#{full_modal_selector} " \
              ".form-kit__field[data-name='understoodLanguages'] " \
              ".select-kit-row[data-value='#{locale}']",
          )
        understood_languages_dropdown.collapse
        result
      end

      def has_removable_understood_language?(locale)
        if understood_languages_d_select?
          return(
            body.has_css?(
              "#{UNDERSTOOD_LANGUAGES} .d-select__chip[data-value='#{locale}'] " \
                ".d-select__chip-remove",
            )
          )
        end

        understood_languages_dropdown.expand
        result =
          body.has_css?(
            "#{UNDERSTOOD_LANGUAGES} " \
              "button.selected-choice[data-value='#{locale}']:not(:disabled)",
          )
        understood_languages_dropdown.collapse
        result
      end

      def add_understood_language(locale)
        if understood_languages_d_select?
          understood_languages_d_select.select_value(locale).close
        else
          understood_languages_dropdown.expand
          understood_languages_dropdown.select_row_by_value(locale)
          understood_languages_dropdown.collapse
        end
        self
      end

      def remove_understood_language(locale)
        if understood_languages_d_select?
          understood_languages_d_select.remove(locale).close
          return self
        end

        understood_languages_dropdown.expand
        body.find("#{UNDERSTOOD_LANGUAGES} button.selected-choice[data-value='#{locale}']").click
        understood_languages_dropdown.collapse
        self
      end

      def automatic_translation_enabled?
        body.has_css?("[data-test-automatically-translate]:checked", visible: :all)
      end

      def disable_automatic_translation
        body.find(".form-kit__field-checkbox label").click
        self
      end

      def save
        click_primary_button
        self
      end

      private

      def understood_languages_dropdown
        PageObjects::Components::SelectKit.new("#{UNDERSTOOD_LANGUAGES} .multi-select")
      end

      def understood_languages_d_select?
        body.find(UNDERSTOOD_LANGUAGES).has_css?(".d-select", wait: 0)
      end

      def understood_languages_d_select
        PageObjects::Components::UiKit::DSelect.at("#{UNDERSTOOD_LANGUAGES} .d-select")
      end
    end
  end
end
