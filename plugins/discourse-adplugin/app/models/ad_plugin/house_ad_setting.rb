# frozen_string_literal: true

module AdPlugin
  class HouseAdSetting
    DEFAULTS = {
      topic_list_top: "",
      topic_above_post_stream: "",
      topic_above_suggested: "",
      post_bottom: "",
      topic_list_between: "",
      nested_roots_between: "",
      above_site_header: "",
    }

    ANONYMOUS_CHANNEL = "/site/house-creatives/anonymous"
    CHANGED_CHANNEL = "/site/house-creatives/changed"

    def self.all
      settings = DEFAULTS.dup

      PluginStoreRow
        .where(plugin_name: AdPlugin::PLUGIN_NAME)
        .where("key LIKE 'ad-setting:%'")
        .each { |psr| settings[psr.key[11..-1].to_sym] = psr.value }

      settings
    end

    # scope is the viewer's Guardian; nil or an anonymous Guardian means the
    # anonymous set, which is what a logged out visitor is served anyway.
    def self.settings_and_ads(scope)
      settings = AdPlugin::HouseAdSetting.all
      ad_names = settings.values.map { |v| v.split("|") }.flatten.uniq

      anonymous = scope.nil? || scope.anonymous?
      secured_category_ids = anonymous ? nil : Category.secured(scope).pluck(:id)

      ads =
        if anonymous
          AdPlugin::HouseAd.all_for_anons
        else
          AdPlugin::HouseAd.all_for_logged_in_users(
            scope,
            secured_category_ids: secured_category_ids,
          )
        end
      ads = ads.select { |ad| ad_names.include?(ad.name) }
      category_ids = target_category_ids(ads, secured_category_ids)

      {
        settings:
          settings.merge(
            after_nth_post: SiteSetting.house_ads_after_nth_post,
            after_nth_topic: SiteSetting.house_ads_after_nth_topic,
            after_nth_root: SiteSetting.house_ads_after_nth_root,
            house_ads_frequency: SiteSetting.house_ads_frequency,
          ),
        creatives:
          ads.to_h do |ad|
            [
              ad.name,
              {
                id: ad.id,
                html: ad.html,
                category_ids: category_ids[ad.id] || [],
                routes: ad.routes.map(&:route_name),
              },
            ]
          end,
      }
    end

    # Delivered whenever a viewer can see any one target category, so only the
    # targets that viewer can open are named back to them.
    def self.target_category_ids(ads, secured_category_ids)
      return {} if ads.empty?

      rows =
        AdPlugin::HouseAd
          .joins(:categories)
          .where(id: ads.map(&:id))
          .pluck("ad_plugin_house_ads.id", "ad_plugin_house_ads_categories.category_id")

      by_ad = rows.group_by(&:first).transform_values { |pairs| pairs.map(&:last) }
      return by_ad if secured_category_ids.nil?

      by_ad.transform_values { |ids| ids & secured_category_ids }
    end

    def self.update(setting_name, value)
      raise Discourse::NotFound if DEFAULTS.keys.exclude?(setting_name.to_sym)

      ad_names = value&.split("|") || []

      raise Discourse::InvalidParameters if value && ad_names.any? { |v| v !~ HouseAd::NAME_REGEX }

      ad_names = (HouseAd.all.map(&:name) & ad_names) unless ad_names.empty?

      new_value = ad_names.join("|")

      if value.nil? || new_value == DEFAULTS[setting_name.to_sym]
        AdPlugin.pstore_delete("ad-setting:#{setting_name}")
      else
        AdPlugin.pstore_set("ad-setting:#{setting_name}", new_value)
      end
      Site.clear_anon_cache!

      publish_settings
    end

    def self.publish_settings
      # The anonymous set is the same for every logged out visitor, so it is
      # pushed and nobody on that channel has to ask for it.
      MessageBus.publish(ANONYMOUS_CHANNEL, settings_and_ads(nil))

      # Which creatives a member may see depends on their groups and category
      # access, so the member channel carries only a ping and each member
      # refetches their own set from AdPlugin::HouseCreativesController.
      MessageBus.publish(
        CHANGED_CHANNEL,
        { refresh: true },
        group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
        max_backlog_size: 1,
      )
    end
  end
end
