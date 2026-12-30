# frozen_string_literal: true

module PageObjects
  module Modals
    class ViewTranslationsModal < PageObjects::Modals::Base
      MODAL_SELECTOR = ".post-translations-modal"

      def select_post_language(locale)
        language_field("post").select(locale)
        self
      end

      def select_topic_language(locale)
        language_field("topic").select(locale)
        self
      end

      def save_post_language
        find("#{full_modal_selector} .post-translations-modal__post-language .--save").click
        self
      end

      def save_topic_language
        find("#{full_modal_selector} .post-translations-modal__topic-language .--save").click
        self
      end

      def has_post_language?(locale)
        language_field("post").has_value?(locale)
      end

      def has_topic_language?(locale)
        language_field("topic").has_value?(locale)
      end

      def has_language_notice?
        has_css?(
          "#{full_modal_selector} .post-translations-modal__post-language .form-kit__container-help-text",
          text: I18n.t("js.post.localizations.modal.language_notice"),
        )
      end

      def has_translation_language?(language)
        has_css?("#{full_modal_selector} .post-translations-modal__locale", text: language)
      end

      private

      def language_field(kind)
        PageObjects::Components::FormKit.new(
          "#{full_modal_selector} .post-translations-modal__#{kind}-language",
        ).field("locale")
      end
    end
  end
end
