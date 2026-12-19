# frozen_string_literal: true

class Admin::Config::SiteSettingsController < Admin::AdminController
  ADMIN_CONFIG_AREA_ALLOWLISTED_HIDDEN_SETTINGS = %i[
    extended_site_description
    about_banner_image
    community_owner
  ]

  # This endpoint is intended to be used only for admin config areas,
  # for a specific collection of site settings. The admin site settings
  # UI itself uses the Admin::SiteSettingsController#index endpoint,
  # which also supports a `category` and `plugin` filter.
  def index
    if params[:plugin].blank? && params[:categories].blank? && params[:filter_names].blank? &&
         SiteSetting.valid_areas.exclude?(params[:filter_area])
      raise Discourse::InvalidParameters
    end

    site_settings =
      SiteSetting.all_settings(
        filter_names: params[:filter_names],
        filter_area: params[:filter_area],
        filter_plugin: params[:plugin],
        filter_categories: Array.wrap(params[:categories]),
        include_locale_setting:
          params[:filter_area] == "localization" ||
            Array.wrap(params[:filter_names]).include?("default_locale"),
        include_hidden: true,
        filter_allowed_hidden: ADMIN_CONFIG_AREA_ALLOWLISTED_HIDDEN_SETTINGS,
        include_secret_values: !api_key_authenticated?,
      )
    site_settings = with_history_flags(site_settings) if params[:plugin].present?

    render_json_dump(site_settings:)
  end

  private

  def with_history_flags(site_settings)
    return site_settings if site_settings.empty?

    history_by_setting =
      DB
        .query(
          <<~SQL,
          SELECT settings.name,
                 EXISTS (
                   SELECT 1
                   FROM user_histories
                   WHERE user_histories.subject = settings.name
                     AND user_histories.action = :action
                 ) AS has_history
          FROM unnest(ARRAY[:setting_names]::text[]) AS settings(name)
        SQL
          setting_names: site_settings.pluck(:setting).map(&:to_s),
          action: UserHistory.actions[:change_site_setting],
        )
        .to_h { |row| [row.name, row.has_history] }

    site_settings.map do |setting|
      setting.merge(has_history: history_by_setting.fetch(setting[:setting].to_s))
    end
  end
end
