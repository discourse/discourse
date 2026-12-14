# frozen_string_literal: true

class PostLocalizationUpdater
  def self.update(post:, locale:, raw:, user:)
    Guardian.new(user).ensure_can_localize_post!(post)
    validate_raw!(raw)

    localization = PostLocalization.find_by(post_id: post.id, locale: locale)
    raise Discourse::NotFound unless localization

    return localization if localization.raw == raw

    localization.raw = raw
    localization.cooked = PrettyText.cook(raw)
    localization.localizer_user_id = user.id
    localization.post_version = post.version
    localization.save!

    Jobs.enqueue(:process_localized_cooked, post_localization_id: localization.id)

    localization
  end

  def self.validate_raw!(raw)
    return if raw.is_a?(String) && raw.length <= SiteSetting.max_post_length

    attribute = PostLocalization.human_attribute_name(:raw)
    message =
      I18n.t(
        "errors.messages.too_long_validation",
        count: SiteSetting.max_post_length,
        length: raw.to_s.length,
      )

    raise Discourse::InvalidParameters.new("#{attribute} #{message}")
  end
  private_class_method :validate_raw!
end
