# frozen_string_literal: true

module DiscourseAi
  module Translation
    class PostLocalizer
      include LocalizableQuota

      def self.localize(post, target_locale = I18n.locale, llm_model: nil)
        if post.blank? || target_locale.blank? ||
             LocaleNormalizer.is_same?(post.locale, target_locale) || post.raw.blank?
          return
        end
        target_locale = target_locale.to_s.sub("-", "_")

        translated_raw =
          PostRawTranslator.new(text: post.raw, target_locale:, post:, llm_model:).translate

        localization =
          PostLocalization.find_or_initialize_by(post_id: post.id, locale: target_locale)

        localization.raw = translated_raw
        localization.cooked = post.cook_localization(translated_raw, Discourse::SYSTEM_USER_ID)
        localization.post_version = post.version
        localization.localizer_user_id = Discourse::SYSTEM_USER_ID
        localization.save!

        cooked_processor = LocalizedCookedPostProcessor.new(localization, post, {})
        begin
          cooked_processor.post_process
          localization.update!(cooked: cooked_processor.html)
        rescue => e
          # Log but don't fail translation if post-processing (oneboxes, images) fails
          Rails.logger.warn(
            "Post-processing failed for localization of post #{post.id} to #{target_locale}: #{e.class} - #{e.message}",
          )
        end

        # Mirrors Jobs::ProcessLocalizedCooked, which only runs for manual edits
        # and rebakes: the first post's translation is the source of the localized
        # topic excerpt.
        if post.is_first_post? &&
             (topic_localization = post.topic.localizations.find_by(locale: target_locale))
          topic_localization.update_excerpt(cooked: localization.cooked)
        end

        localization
      end

      def self.model_name
        "post"
      end
    end
  end
end
