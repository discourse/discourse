# frozen_string_literal: true

class TopicLocalizationUpdater
  def self.update(topic:, locale:, title:, user:)
    Guardian.new(user).ensure_can_localize_topic!(topic)
    validate_title!(title)

    localization = TopicLocalization.find_by(topic_id: topic.id, locale: locale)
    raise Discourse::NotFound unless localization

    return localization if localization.title == title

    localization.title = title
    localization.fancy_title = Topic.fancy_title(title)
    localization.localizer_user_id = user.id
    localization.save!
    localization
  end

  def self.validate_title!(title)
    return if title.is_a?(String) && title.length <= SiteSetting.max_topic_title_length

    attribute = TopicLocalization.human_attribute_name(:title)
    message = I18n.t("errors.messages.too_long", count: SiteSetting.max_topic_title_length)

    raise Discourse::InvalidParameters.new("#{attribute} #{message}")
  end
  private_class_method :validate_title!
end
