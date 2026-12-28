# frozen_string_literal: true

# name: discourse-adplugin
# about: Allows admins to configure advertisements, and integrates with external ad platforms.
# meta_topic_id: 33734
# version: 1.2.5
# authors: Vi and Sarah (@ladydanger and @cyberkoi)
# url: https://github.com/discourse/discourse/tree/main/plugins/discourse-adplugin

register_asset "stylesheets/adplugin.scss"
register_asset "stylesheets/admin/dfp-category-settings.scss", :admin
register_svg_icon "rectangle-ad"

add_admin_route "admin.adplugin.house_ads.title", "discourse-adplugin", use_new_show_route: true

enabled_site_setting :discourse_adplugin_enabled

module ::AdPlugin
  PLUGIN_NAME = "discourse-adplugin"
end

require_relative "lib/adplugin/engine"
require_relative "lib/ad_plugin/ad_type"

after_initialize do
  require_relative "app/controllers/ad_plugin/house_ad_settings_controller"
  require_relative "app/controllers/ad_plugin/house_ads_controller"
  require_relative "app/controllers/ad_plugin/dfp_category_settings_controller"
  require_relative "app/controllers/adstxt_controller"
  require_relative "app/controllers/ad_plugin/ad_impressions_controller"
  require_relative "app/serializers/ad_plugin/house_ad_serializer"
  require_relative "app/serializers/ad_plugin/dfp_category_setting_serializer"

  require_relative "app/models/ad_plugin/house_ad_setting"
  require_relative "app/models/ad_plugin/house_ad"
  require_relative "app/models/ad_plugin/dfp_category_setting"
  require_relative "app/models/ad_plugin/ad_impression"
  require_relative "app/models/concerns/reports/ad_plugin"
  require_relative "lib/adplugin/category_extensions"
  require_relative "lib/adplugin/guardian_extensions"

  reloadable_patch do
    Category.prepend AdPlugin::CategoryExtensions
    Guardian.prepend AdPlugin::GuardianExtensions
    Report.include(Reports::AdPlugin)
  end

  Discourse::Application.routes.append do
    get "/ads.txt" => "adstxt#index"

    post "/ad_plugin/ad_impressions/:id" => "ad_plugin/ad_impressions#update"
    patch "/ad_plugin/ad_impressions/:id" => "ad_plugin/ad_impressions#update"
    post "/ad_plugin/ad_impressions" => "ad_plugin/ad_impressions#create"
    get "/ad_plugin/dfp_category_settings" => "ad_plugin/dfp_category_settings#map"

    mount AdPlugin::Engine, at: "/admin/plugins/pluginad", constraints: AdminConstraint.new

    # HTML routes for admin SPA (full page refresh support)
    scope "/admin/plugins/discourse-adplugin", constraints: AdminConstraint.new do
      get "/house-ads" => "ad_plugin/house_ads#index", :format => false
      get "/house-ads/:id" => "ad_plugin/house_ads#show", :format => false
      put "/house-ads/:id" => "ad_plugin/house_ads#update", :format => false
      delete "/house-ads/:id" => "ad_plugin/house_ads#destroy", :format => false
      post "/house-ads" => "ad_plugin/house_ads#create", :format => false
      put "/house-settings/:id" => "ad_plugin/house_ad_settings#update", :format => false

      get "/dfp-settings" => "ad_plugin/dfp_category_settings#index", :format => false
      get "/dfp-settings/new" => "ad_plugin/dfp_category_settings#index", :format => false
      get "/dfp-settings/:id/edit" => "ad_plugin/dfp_category_settings#index", :format => false
    end
  end

  on(:category_updated) do |category|
    if AdPlugin::DfpCategorySetting.exists?(category_id: category.id)
      AdPlugin::DfpCategorySetting.publish_site_settings
    end
  end

  add_to_serializer :site, :dfp_category_settings do
    AdPlugin::DfpCategorySetting.site_settings_for(scope)
  end

  MessageBus.register_client_message_filter("/site/house-creatives/logged-in") do |message|
    message.data.is_a?(Hash) && message.data.empty?
  end

  add_to_serializer :site, :house_creatives do
    AdPlugin::HouseAdSetting.settings_and_ads(for_anons: scope.anonymous?, scope: scope)
  end

  add_to_serializer :site, :ad_types do
    AdPlugin::AdType.types
  end

  add_to_serializer :topic_view, :tags_disable_ads do
    return false if !SiteSetting.tagging_enabled || !SiteSetting.no_ads_for_tags.present?
    return false if object.topic.tags.empty?
    !(SiteSetting.no_ads_for_tags.split("|") & object.topic.tags.map(&:name)).empty?
  end

  add_to_serializer :current_user, :show_dfp_ads do
    scope.show_dfp_ads?
  end

  add_to_serializer :current_user, :show_adsense_ads do
    scope.show_adsense_ads?
  end

  add_to_serializer :current_user, :show_carbon_ads do
    scope.show_carbon_ads?
  end

  add_to_serializer :current_user, :show_amazon_ads do
    scope.show_amazon_ads?
  end

  add_to_serializer :current_user, :show_adbutler_ads do
    scope.show_adbutler_ads?
  end

  add_to_serializer :current_user, :show_to_groups do
    scope.show_to_groups?
  end
end
