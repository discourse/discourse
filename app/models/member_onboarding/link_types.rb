# frozen_string_literal: true

module MemberOnboarding
  module LinkTypes
    SETTINGS_PATHS = {
      "profile" => "/my/preferences/profile",
      "notifications" => "/my/preferences/notifications",
      "account" => "/my/preferences/account",
    }.freeze
    PATH_PREFIXES = { "category" => "/c/", "topic" => "/t/" }.freeze

    def self.all
      ["custom", *path_prefixes.keys, *SETTINGS_PATHS.keys]
    end

    def self.settings_path(type)
      SETTINGS_PATHS[type]
    end

    def self.valid_url?(type, url)
      return false unless url.is_a?(String)
      return url == settings_path(type) if settings_path(type)
      return false if !url.match?(%r{\A/(?!/)[^\s\\]*\z}) && !url.match?(%r{\Ahttps?://[^\s\\]+\z}i)

      return true if type == "custom"

      prefix = path_prefixes[type]
      prefix.present? && url.start_with?(prefix) && url.length > prefix.length
    end

    def self.path_prefixes
      PATH_PREFIXES.merge(
        DiscoursePluginRegistry.member_onboarding_link_types.to_h do |link_type|
          link_type.values_at(:type, :path_prefix)
        end,
      )
    end
  end
end
