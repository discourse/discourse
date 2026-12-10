# frozen_string_literal: true

class TopicLocalizationCreator
  def self.create(topic:, locale:, title:, user:)
    Guardian.new(user).ensure_can_localize_topic!(topic)
    validate_locale!(locale, topic)
    validate_title!(title)

    excerpt = nil
    first_post = topic.first_post
    if first_post && !topic.first_post_hidden?
      post_localization = first_post.localizations.find_by(locale:)
      if post_localization
        excerpt =
          Post.excerpt(
            post_localization.cooked,
            SiteSetting.topic_excerpt_maxlength,
            strip_links: true,
            strip_images: true,
          )
      end
    end

    TopicLocalization.create!(
      topic_id: topic.id,
      locale: locale,
      title: title,
      fancy_title: Topic.fancy_title(title),
      localizer_user_id: user.id,
      excerpt: excerpt,
    )
  end

  def self.validate_locale!(locale, topic)
    if locale.is_a?(String) && SiteSetting.content_localization_locales.include?(locale) &&
         !LocaleNormalizer.is_same?(locale, topic.locale)
      return
    end

    raise Discourse::InvalidParameters.new(:locale)
  end
  private_class_method :validate_locale!

  def self.validate_title!(title)
    return if title.is_a?(String) && title.length <= SiteSetting.max_topic_title_length

    attribute = TopicLocalization.human_attribute_name(:title)
    message = I18n.t("errors.messages.too_long", count: SiteSetting.max_topic_title_length)

    raise Discourse::InvalidParameters.new("#{attribute} #{message}")
  end
  private_class_method :validate_title!
end
