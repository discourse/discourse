# frozen_string_literal: true

module Onebox
  module Engine
    class InstagramOnebox
      include Engine
      include StandardEmbed

      # Instagram no longer reports media dimensions. The embed is at most 540px
      # wide, and this height fits a 4:5 portrait post plus the embed chrome.
      EMBED_WIDTH = 540
      EMBED_HEIGHT = 883

      PATH_REGEX = %r{^/(?:[\w\-.]+/)?(p|tv|reel)/([a-zA-Z\d_-]+)/?(?:\?.*)?$}

      matches_domain("www.instagram.com", "instagram.com", "instagr.am")
      always_https
      requires_iframe_origins "https://www.instagram.com"

      def self.matches_path(path)
        path.match?(PATH_REGEX)
      end

      def clean_url
        type, id = uri.path.match(PATH_REGEX).captures
        "https://www.instagram.com/#{type}/#{id}"
      end

      def placeholder_html
        return generic_onebox.placeholder_html unless embeddable?

        ::Onebox::Helpers.image_placeholder_html
      end

      def to_html
        return generic_onebox.to_html unless embeddable?

        <<-HTML
          <iframe
            src="#{clean_url}/embed"
            width="#{EMBED_WIDTH}"
            height="#{EMBED_HEIGHT}"
            frameborder="0"
          ></iframe>
        HTML
      end

      protected

      def embeddable?
        get_oembed.data.present?
      rescue MultiJson::ParseError
        false
      end

      def generic_onebox
        @generic_onebox ||=
          AllowlistedGenericOnebox.new(url, timeout).tap { |onebox| onebox.options = options }
      end

      def access_token
        (options[:facebook_app_access_token] || Onebox.options.facebook_app_access_token).to_s
      end

      def get_oembed_url
        if access_token != ""
          "https://graph.facebook.com/v9.0/instagram_oembed?url=#{clean_url}&access_token=#{access_token}"
        else
          # The following is officially deprecated by Instagram, but works in some limited circumstances.
          "https://api.instagram.com/oembed/?url=#{clean_url}"
        end
      end
    end
  end
end
