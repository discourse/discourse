# frozen_string_literal: true

class Admin::SiteTextsController < Admin::AdminController
  PREFERRED_KEYS = %w[login_required.welcome_message system_messages.usage_tips.text_body_template]

  RESTRICTED_KEYS =
    Set[
      "user_notifications.confirm_old_email.title",
      "user_notifications.confirm_old_email.subject_template",
      "user_notifications.confirm_old_email.text_body_template",
      "user_notifications.confirm_old_email_add.title",
      "user_notifications.confirm_old_email_add.subject_template",
      "user_notifications.confirm_old_email_add.text_body_template",
      "js.powered_by_discourse"
    ].freeze

  def self.restricted_key?(key)
    RESTRICTED_KEYS.include?(key)
  end

  def index
    overridden = params[:overridden] == "true"
    outdated = params[:outdated] == "true"
    untranslated = params[:untranslated] == "true"
    only_selected_locale = params[:only_selected_locale] == "true"
    extras = {
      themes:
        Theme
          .order(:name, :id)
          .pluck(:id, :name, :enabled)
          .map { |id, name, enabled| { id:, name:, enabled: } },
    }
    theme = Theme.find(params[:theme_id]) if params[:theme_id].present?

    query = params[:q] || ""

    locale = fetch_locale(params[:locale])

    if query.blank? && !overridden && !outdated && !untranslated && !theme
      extras[:recommended] = true
      results = PREFERRED_KEYS.map { |key| record_for(key:, locale:) }
    else
      results =
        (
          if theme
            []
          else
            find_translations(
              query,
              overridden,
              outdated,
              locale,
              untranslated,
              only_selected_locale,
            )
          end
        )
      results.concat(
        ThemeTranslationManager.search_site_texts(
          query,
          locale:,
          theme:,
          overridden:,
          outdated:,
          untranslated:,
          only_selected_locale:,
        ),
      )

      results.reject! { |r| RESTRICTED_KEYS.include?(r[:id]) }

      if results.any?
        extras[:regex] = I18n::Backend::DiscourseI18n.create_search_regexp(query, as_string: true)
      end

      results.sort_by! { |result| result[:id] }
    end

    page = params[:page].to_i
    raise Discourse::InvalidParameters.new(:page) if page < 0

    per_page = 50
    first = page * per_page
    last = first + per_page

    extras[:has_more] = true if results.size > last

    if LocaleSiteSetting.fallback_locale(locale).present?
      extras[:fallback_locale] = LocaleSiteSetting.fallback_locale(locale)
    end

    overridden = overridden_keys(locale)
    records =
      (results[first..last - 1] || []).map do |record|
        if ThemeTranslationManager::SITE_TEXT_ID_PATTERN.match?(record[:id])
          record
        else
          serialize_data(
            record,
            SiteTextSerializer,
            root: false,
            overridden_keys: overridden,
            include_preview_default: true,
          )
        end
      end
    render_json_dump({ site_texts: records }, rest_serializer: true, extras:)
  end

  def show
    locale = fetch_locale(params[:locale])
    if theme_site_text?
      text = ThemeTranslationManager.find_site_text(params[:id], locale:)
      raise Discourse::NotFound unless text
      return render_json_dump({ site_text: text.site_text }, rest_serializer: true)
    end
    site_text = find_site_text(locale)
    render_serialized(site_text, SiteTextSerializer, root: "site_text", rest_serializer: true)
  end

  def update
    locale = fetch_locale(params.dig(:site_text, :locale))
    return update_theme_text(locale) if theme_site_text?

    site_text = find_site_text(locale)
    value = site_text[:value] = params.dig(:site_text, :value)
    id = site_text[:id]
    old_value = I18n.with_locale(locale) { I18n.t(id) }

    translation_override = TranslationOverride.upsert!(locale, id, value)

    if translation_override.errors.empty?
      StaffActionLogger.new(current_user).log_site_text_change(id, value, old_value)
      system_badge_id = Badge.find_system_badge_id_from_translation_key(id)
      if system_badge_id.present? && is_badge_title?(id)
        Jobs.enqueue(
          :bulk_user_title_update,
          new_title: value,
          granted_badge_id: system_badge_id,
          action: Jobs::BulkUserTitleUpdate::UPDATE_ACTION,
        )
      end
      render_serialized(site_text, SiteTextSerializer, root: "site_text", rest_serializer: true)
    else
      render json:
               failed_json.merge(message: translation_override.errors.full_messages.join("\n\n")),
             status: :unprocessable_entity
    end
  end

  def revert
    locale = fetch_locale(params[:locale])
    return update_theme_text(locale, revert: true) if theme_site_text?

    site_text = find_site_text(locale)
    id = site_text[:id]
    old_text = I18n.with_locale(locale) { I18n.t(id) }
    TranslationOverride.revert!(locale, id)

    site_text = find_site_text(locale)
    StaffActionLogger.new(current_user).log_site_text_change(id, site_text[:value], old_text)
    system_badge_id = Badge.find_system_badge_id_from_translation_key(id)
    if system_badge_id.present?
      Jobs.enqueue(
        :bulk_user_title_update,
        granted_badge_id: system_badge_id,
        action: Jobs::BulkUserTitleUpdate::RESET_ACTION,
      )
    end
    render_serialized(site_text, SiteTextSerializer, root: "site_text", rest_serializer: true)
  end

  # Spike: a form's texts in one request, all or nothing (the welcome banner
  # saves six). A blank value reverts a text to its default. Theme texts and
  # badge titles keep their own endpoints.
  def bulk_update
    locale = fetch_locale(params[:locale])
    texts = params.require(:site_texts)
    raise Discourse::InvalidParameters.new(:site_texts) if !texts.respond_to?(:to_unsafe_h)

    changes =
      texts.to_unsafe_h.map do |id, value|
        if !value.is_a?(String) || ThemeTranslationManager::SITE_TEXT_ID_PATTERN.match?(id) ||
             is_badge_title?(id)
          raise Discourse::InvalidParameters.new(:site_texts)
        end
        [find_site_text(locale, id)[:id], value]
      end

    errors = []
    TranslationOverride.transaction do
      changes.each do |id, value|
        old_value = I18n.with_locale(locale) { I18n.t(id) }
        if value.blank?
          TranslationOverride.revert!(locale, id)
          value = I18n.overrides_disabled { I18n.t(id, locale:) }
        else
          override = TranslationOverride.upsert!(locale, id, value)
          next errors.concat(override.errors.full_messages) if override.errors.present?
        end
        StaffActionLogger.new(current_user).log_site_text_change(id, value, old_value)
      end
      raise ActiveRecord::Rollback if errors.present?
    end

    if errors.present?
      render json: failed_json.merge(message: errors.join("\n\n")), status: :unprocessable_entity
    else
      render json: success_json
    end
  end

  def dismiss_outdated
    locale = fetch_locale(params[:locale])
    override =
      if theme_site_text?
        text = ThemeTranslationManager.find_site_text(params[:id], locale:)
        raise Discourse::NotFound unless text
        guardian.ensure_can_edit_theme!(text.theme)
        text.db_record
      else
        TranslationOverride.find_by(locale: locale, translation_key: params[:id])
      end

    raise Discourse::NotFound if override.blank?

    if override.make_up_to_date!
      render json: success_json
    else
      render json: failed_json.merge(message: "Can only dismiss outdated translations"),
             status: :unprocessable_entity
    end
  end

  def get_reseed_options
    render_json_dump(
      categories: SeedData::Categories.with_default_locale.reseed_options,
      topics: SeedData::Topics.with_default_locale.reseed_options,
    )
  end

  def reseed
    hijack do
      if params[:category_ids].present?
        SeedData::Categories.with_default_locale.update(site_setting_names: params[:category_ids])
      end

      if params[:topic_ids].present?
        SeedData::Topics.with_default_locale.update(site_setting_names: params[:topic_ids])
      end

      render json: success_json
    end
  end

  protected

  def theme_site_text?
    ThemeTranslationManager::SITE_TEXT_ID_PATTERN.match?(params[:id])
  end

  def update_theme_text(locale, revert: false)
    text = ThemeTranslationManager.find_site_text(params[:id], locale:)
    raise Discourse::NotFound unless text
    guardian.ensure_can_edit_theme!(text.theme)

    old_value = text.value
    if revert
      text.revert!
    else
      value = params.require(:site_text)[:value]
      raise Discourse::InvalidParameters.new(:value) unless value.is_a?(String)
      text.theme.with_lock do
        text.theme.theme_translation_overrides.reload
        text.value = value
      end
    end
    record = text.site_text
    StaffActionLogger.new(current_user).log_site_text_change(record[:id], record[:value], old_value)
    render_json_dump({ site_text: record }, rest_serializer: true)
  rescue ActiveRecord::RecordInvalid => e
    render_json_error e, type: :record_invalid, status: :unprocessable_entity
  end

  def is_badge_title?(id = "")
    badge_parts = id.split(".")
    badge_parts[0] == "badges" && badge_parts[2] == "name"
  end

  def record_for(key:, value: nil, locale:)
    en_key = TranslationOverride.transform_pluralized_key(key)
    value ||= I18n.with_locale(locale) { I18n.t(key) }

    interpolation_keys =
      I18nInterpolationKeysFinder.find(I18n.overrides_disabled { I18n.t(en_key, locale: :en) })
    custom_keys = TranslationOverride.custom_interpolation_keys(en_key)
    { id: key, value:, locale:, interpolation_keys: (interpolation_keys | custom_keys).sort }
  end

  PLURALIZED_REGEX = /(.*)\.(zero|one|two|few|many|other)\z/

  def find_site_text(locale, id = params[:id])
    if RESTRICTED_KEYS.include?(id)
      raise Discourse::InvalidAccess.new(
              nil,
              nil,
              custom_message: "email_template_cant_be_modified",
            )
    end

    if I18n.exists?(id, locale) || TranslationOverride.exists?(locale: locale, translation_key: id)
      return record_for(key: id, locale: locale)
    end

    if PLURALIZED_REGEX.match(id)
      value = fix_plural_keys($1, {}, locale).detect { |plural| plural[0] == $2.to_sym }
      return record_for(key: id, value: value[1], locale: value[2]) if value
    end

    raise Discourse::NotFound
  end

  def find_translations(query, overridden, outdated, locale, untranslated, only_selected_locale)
    translations = Hash.new { |hash, key| hash[key] = {} }
    search_results =
      I18n.with_locale(locale) do
        I18n.search(query, only_overridden: overridden, only_untranslated: untranslated)
      end

    if outdated
      outdated_keys =
        TranslationOverride.where(status: %i[outdated invalid_interpolation_keys]).pluck(
          :translation_key,
        )
      search_results.select! { |k, _| outdated_keys.include?(k) }
    end

    search_results.each do |key, value|
      if PLURALIZED_REGEX.match(key)
        translations[$1][$2] = value
      else
        translations[key] = value
      end
    end

    results = []

    translations.each do |key, value|
      next unless I18n.exists?(key, :en)

      if value.is_a?(Hash)
        fix_plural_keys(key, value, locale, only_selected_locale).each do |plural|
          plural_key = plural[0]
          plural_value = plural[1]

          results << record_for(
            key: "#{key}.#{plural_key}",
            value: plural_value,
            locale: plural.last,
          )
        end
      else
        value = I18n.with_locale(locale) { I18n.t(key) } if only_selected_locale
        results << record_for(key: key, value: value, locale: locale)
      end
    end

    results
  end

  def fix_plural_keys(key, value, locale, only_selected_locale = false)
    value = value.with_indifferent_access
    plural_keys = I18n.with_locale(locale) { I18n.t("i18n.plural.keys") }

    fallback_value = I18n.t(key, locale: :en, default: {})
    plural_keys.map do |k|
      if value[k]
        value[k] = I18n.with_locale(locale) { I18n.t("#{key}.#{k}") } if only_selected_locale
        [k, value[k], locale]
      else
        [k, fallback_value[k] || fallback_value[:other], :en]
      end
    end
  end

  def overridden_keys(locale)
    TranslationOverride.where(locale: locale).pluck(:translation_key)
  end

  def fetch_locale(locale_from_params)
    locale_from_params.tap do |locale|
      if locale.blank? || !I18n.locale_available?(locale)
        raise Discourse::InvalidParameters.new(:locale)
      end
    end
  end
end
