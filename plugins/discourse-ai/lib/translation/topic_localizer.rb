# frozen_string_literal: true

module DiscourseAi
  module Translation
    class TopicLocalizer
      include LocalizableQuota

      def self.localize(
        topic,
        target_locale = I18n.locale,
        topic_title_llm_model: nil,
        post_raw_llm_model: nil
      )
        if topic.blank? || target_locale.blank? ||
             LocaleNormalizer.is_same?(topic.locale, target_locale)
          return
        end

        target_locale = target_locale.to_s.sub("-", "_")

        translated_title =
          TopicTitleTranslator.new(
            text: topic.title,
            target_locale:,
            topic:,
            llm_model: topic_title_llm_model,
          ).translate
        translated_excerpt = nil

        translated_excerpt =
          PostRawTranslator.new(
            text: topic.excerpt,
            target_locale:,
            topic:,
            llm_model: post_raw_llm_model,
          ).translate if topic.excerpt.present?

        localization =
          TopicLocalization.find_or_initialize_by(topic_id: topic.id, locale: target_locale)

        localization.title = translated_title
        localization.fancy_title = Topic.fancy_title(translated_title)
        localization.excerpt =
          if translated_excerpt.present?
            Post.excerpt(
              PrettyText.cook(translated_excerpt),
              SiteSetting.topic_excerpt_maxlength,
              strip_links: true,
              strip_images: true,
            )
          end
        localization.localizer_user_id = Discourse.system_user.id
        localization.save!
        localization
      end

      def self.model_name
        "topic"
      end
    end
  end
end
