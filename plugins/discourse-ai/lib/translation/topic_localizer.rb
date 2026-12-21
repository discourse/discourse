# frozen_string_literal: true

module DiscourseAi
  module Translation
    class TopicLocalizer
      include LocalizableQuota

      def self.localize(topic, target_locale = I18n.locale, topic_title_llm_model: nil)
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

        # Localized excerpts are derived from the translated first post (see
        # PostLocalizer and Jobs::ProcessLocalizedCooked), never translated on
        # their own: the post pipeline already translates that same text. Topic
        # lists and the crawl view fall back to the source excerpt until one
        # exists.
        localization =
          TopicLocalization.find_or_initialize_by(topic_id: topic.id, locale: target_locale)

        localization.title = translated_title
        localization.fancy_title = Topic.fancy_title(translated_title)
        localization.localizer_user_id = Discourse.system_user.id
        localization.excerpt = derived_excerpt(topic, target_locale) if localization.excerpt.blank?
        localization.save!
        localization
      end

      def self.model_name
        "topic"
      end

      # Mirrors TopicLocalizationCreator: the excerpt only exists once the first
      # post's translation does, and hidden first posts must not expose one.
      def self.derived_excerpt(topic, target_locale)
        first_post = topic.first_post
        return if !first_post || topic.first_post_hidden?

        post_localization = first_post.localizations.find_by(locale: target_locale)
        return if post_localization.blank?

        Post.excerpt(
          post_localization.cooked,
          SiteSetting.topic_excerpt_maxlength,
          strip_links: true,
          strip_images: true,
        )
      end
      private_class_method :derived_excerpt
    end
  end
end
