# frozen_string_literal: true

module DiscourseEvents
  module Events
    # A onebox is generated under the settings of the moment, and one stored on
    # an event never expires. Storing this digest with it lets a changed setting
    # retire the copy at once, whatever fetching it again returns.
    module StoredOneboxPolicy
      SETTINGS = %i[
        allowed_onebox_iframes
        allowed_iframes
        blocked_onebox_domains
        block_onebox_on_redirect
        block_hotlinked_media
        block_hotlinked_media_exceptions
        lazy_videos_enabled
        lazy_youtube_enabled
        lazy_vimeo_enabled
        lazy_tiktok_enabled
      ]

      def self.digest
        values = SETTINGS.map { |name| SiteSetting.get(name) if SiteSetting.has_setting?(name) }
        Digest::SHA1.hexdigest(values.to_json)
      end
    end
  end
end
