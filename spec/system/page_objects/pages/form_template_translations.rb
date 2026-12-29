# frozen_string_literal: true

module PageObjects
  module Pages
    class FormTemplateTranslations < PageObjects::Pages::Base
      def select_language(locale)
        PageObjects::Components::DNativeSelect.new("#form-template-target-locale").select(locale)
        self
      end

      def has_language_option?(text)
        has_css?("#form-template-target-locale option:checked", text:, visible: :all)
      end

      def fill_in_translation(source, text)
        row(source).find("input, textarea").fill_in(with: text)
        self
      end

      def has_translation?(source, text)
        row(source).has_field?(with: text)
      end

      def has_review_note?(previous)
        has_css?(".form-template-translations__review", text: previous)
      end

      def has_no_review_note?
        has_no_css?(".form-template-translations__review")
      end

      def keep_translation
        find(".form-template-translations__review .btn").click
        self
      end

      def save
        find(".form-template-translations__form .form-kit__button.btn-primary").click
        self
      end

      def preview
        find(".form-template-translations__preview").click
        self
      end

      def has_preview_label?(text)
        has_css?(".form-template-form-preview-modal .form-template-field__label", exact_text: text)
      end

      def close_preview
        find(".form-template-form-preview-modal .modal-close").click
        self
      end

      private

      def row(source)
        find(
          ".form-template-translations__group .form-kit__container-title",
          exact_text: source,
        ).ancestor(".form-kit__field")
      end
    end
  end
end
