# frozen_string_literal: true

class Admin::SiteSettingsController < Admin::AdminController
  # On an archived site the only site setting an admin may change is
  # `site_archived` itself (to toggle archive back off). The guard inside
  # #update blocks every other setting.
  allow_when_archived :update

  rescue_from Discourse::InvalidParameters do |e|
    render_json_error e.message, status: 422
  end

  rescue_from Discourse::InvalidHTMLParameters do |e|
    render_json_error e.html_message, html_message: true, status: 422
  end

  def index
    params.permit(:categories, :plugin, :names)
    render_json_dump(
      site_settings:
        SiteSetting.all_settings(
          filter_categories: params[:categories],
          filter_plugin: params[:plugin],
          filter_names: params[:names],
          include_secret_values: !api_key_authenticated?,
        ),
      default_theme:
        BasicThemeSerializer.new(Theme.find_default, scope: guardian, root: false).as_json,
    )
  end

  def update
    id = params.require(:id)

    if id === "bulk_update"
      settings =
        params[:settings].to_unsafe_h.map do |setting_name, config|
          { setting_name:, value: config[:value], backfill: config[:backfill] }
        end
    else
      backfill = params[:update_existing_user]
      settings = [{ setting_name: id, value: params[id], backfill: }]
    end

    if SiteSetting.site_archived && settings.any? { |s| s[:setting_name].to_s != "site_archived" }
      raise Discourse::SiteArchived
    end

    # TODO: remove once the site setting is no longer hidden
    allow_changing_hidden = %i[enable_site_owner_onboarding]

    # The new admin navigation edits the About page's hidden settings on its
    # settings form, so it saves them here.
    if UpcomingChanges.enabled_for_user?(:admin_new_navigation, current_user)
      allow_changing_hidden += about_hidden_settings(settings)
      settings = with_cooked_about_description(settings)
    end

    SiteSetting::Update.call(
      guardian:,
      params: {
        settings:,
      },
      options: {
        allow_changing_hidden:,
      },
    ) do
      on_success { head :no_content }
      on_exceptions do |e|
        raise e if e.is_a?(Discourse::InvalidParameters)
        raise Discourse::InvalidParameters, e.message
      end
      on_failed_policy(:settings_are_not_deprecated) do |policy|
        raise Discourse::InvalidParameters, policy.reason
      end
      on_failed_policy(:settings_are_visible) do |policy|
        raise Discourse::InvalidParameters, policy.reason
      end
      on_failed_policy(:settings_are_unshadowed_globally) do |policy|
        raise Discourse::InvalidParameters, policy.reason
      end
      on_failed_policy(:settings_are_configurable) do |policy|
        raise Discourse::InvalidParameters, policy.reason
      end
    end
  end

  def user_count
    params.require(:site_setting_id)
    id = params[:site_setting_id]
    raise Discourse::NotFound unless id.start_with?("default_")
    raise Discourse::NotFound unless SiteSetting.has_setting?(id)
    new_value = value_or_default(params[id])

    raise_access_hidden_setting(id)
    previous_value = value_or_default(SiteSetting.public_send(id))
    json = {}

    if (user_option = SiteSettingUpdateExistingUsers.user_options[id.to_sym]).present?
      if user_option == "text_size_key"
        previous_value = UserOption.text_sizes[previous_value.to_sym]
      elsif user_option == "title_count_mode_key"
        previous_value = UserOption.title_count_modes[previous_value.to_sym]
      end

      json[:user_count] = SiteSettingUpdateExistingUsers.user_options_on_default(
        user_option,
        previous_value,
      ).count
    elsif id.start_with?("default_categories_")
      previous_category_ids = previous_value.split("|")
      new_category_ids = new_value.split("|")

      notification_level = SiteSettingUpdateExistingUsers.category_notification_level(id)

      user_ids =
        CategoryUser
          .where(
            category_id: previous_category_ids - new_category_ids,
            notification_level: notification_level,
          )
          .distinct
          .pluck(:user_id)
      user_ids +=
        User
          .real
          .joins("CROSS JOIN categories c")
          .joins("LEFT JOIN category_users cu ON users.id = cu.user_id AND c.id = cu.category_id")
          .where(staged: false)
          .where(
            "c.id IN (?) AND cu.notification_level IS NULL",
            new_category_ids - previous_category_ids,
          )
          .distinct
          .pluck("users.id")

      json[:user_count] = user_ids.uniq.count
    elsif id.start_with?("default_tags_")
      previous_tag_ids = Tag.where(name: previous_value.split("|")).pluck(:id)
      new_tag_ids = Tag.where(name: new_value.split("|")).pluck(:id)

      notification_level = SiteSettingUpdateExistingUsers.tag_notification_level(id)

      user_ids =
        TagUser
          .where(tag_id: previous_tag_ids - new_tag_ids, notification_level: notification_level)
          .distinct
          .pluck(:user_id)
      user_ids +=
        User
          .real
          .joins("CROSS JOIN tags t")
          .joins("LEFT JOIN tag_users tu ON users.id = tu.user_id AND t.id = tu.tag_id")
          .where(staged: false)
          .where("t.id IN (?) AND tu.notification_level IS NULL", new_tag_ids - previous_tag_ids)
          .distinct
          .pluck("users.id")

      json[:user_count] = user_ids.uniq.count
    elsif SiteSettingUpdateExistingUsers.is_sidebar_default_setting?(id)
      json[:user_count] = SidebarSiteSettingsBackfiller.new(
        id,
        previous_value: previous_value,
        new_value: new_value,
      ).number_of_users_to_backfill
    end

    render json: json
  end

  private

  # The cooked description is derived from the saved markdown. One sent in
  # the request stays hidden, so it's rejected as on the About endpoint.
  def about_hidden_settings(settings)
    if cooked_about_description_sent?(settings)
      Admin::Config::AboutController::HIDDEN_SETTINGS - %i[extended_site_description_cooked]
    else
      Admin::Config::AboutController::HIDDEN_SETTINGS
    end
  end

  def with_cooked_about_description(settings)
    return settings if cooked_about_description_sent?(settings)

    description = settings.find { |s| s[:setting_name].to_s == "extended_site_description" }
    return settings if !description

    settings +
      [
        {
          setting_name: "extended_site_description_cooked",
          value: Admin::Config::AboutController.cooked_description(description[:value]),
        },
      ]
  end

  def cooked_about_description_sent?(settings)
    settings.any? { |s| s[:setting_name].to_s == "extended_site_description_cooked" }
  end

  def raise_access_hidden_setting(id)
    id = id.to_sym

    if SiteSetting.hidden_settings.include?(id)
      raise Discourse::InvalidParameters, "You are not allowed to change hidden settings"
    end

    if SiteSetting.plugins[id] && !Discourse.plugins_by_name[SiteSetting.plugins[id]].configurable?
      raise Discourse::InvalidParameters, "You are not allowed to change unconfigurable settings"
    end
  end

  def value_or_default(value)
    value.nil? ? "" : value
  end
end
