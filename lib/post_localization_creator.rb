# frozen_string_literal: true

class PostLocalizationCreator
  def self.create(post:, locale:, raw:, user:)
    Guardian.new(user).ensure_can_localize_post!(post)
    validate_locale!(locale, post)
    validate_raw!(raw)

    localization =
      PostLocalization.create!(
        post: post,
        locale: locale,
        raw: raw,
        cooked: post.cook_localization(raw, user.id),
        post_version: post.version,
        localizer_user_id: user.id,
      )

    Jobs.enqueue(:process_localized_cooked, post_localization_id: localization.id)

    localization
  end

  def self.validate_locale!(locale, post)
    if locale.is_a?(String) && SiteSetting.content_localization_locales.include?(locale) &&
         !LocaleNormalizer.is_same?(locale, post.locale)
      return
    end

    raise Discourse::InvalidParameters.new(:locale)
  end
  private_class_method :validate_locale!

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
