# frozen_string_literal: true

require "htmlentities"
require "ipaddr"

module Onebox
  module Engine
    class AllowlistedGenericOnebox
      include Engine
      include StandardEmbed
      include LayoutSupport

      def self.priority
        200
      end

      # Often using the `html` attribute is not what we want, like for some blogs that
      # include the entire page HTML. However for some providers like Flickr it allows us
      # to return gifv and galleries.
      def self.default_html_providers
        { "Flickr" => ["flickr.com"], "Meetup" => ["meetup.com"] }
      end

      def self.html_providers
        @html_providers ||= default_html_providers.dup
      end

      def self.html_providers=(new_provs)
        @html_providers = new_provs
      end

      # A re-written URL converts http:// -> https://
      def self.rewrites
        @rewrites ||= https_hosts.dup
      end

      def self.rewrites=(new_list)
        @rewrites = new_list
      end

      def self.https_hosts
        %w[slideshare.net dailymotion.com livestream.com imgur.com flickr.com]
      end

      def self.article_html_hosts
        %w[imdb.com]
      end

      def self.host_matches(uri, list)
        !!list.find { |h| /(^|\.)#{Regexp.escape(h)}$/.match(uri.host) }
      end

      def self.allowed_twitter_labels
        ["brand", "price", "usd", "cad", "reading time", "likes"]
      end

      def self.===(other)
        if other.is_a?(URI)
          (
            begin
              IPAddr.new(other.hostname)
            rescue StandardError
              nil
            end
          ).nil?
        else
          true
        end
      end

      def to_html
        rewrite_https(generic_html)
      end

      def placeholder_html
        return article_html if is_article? || force_article_html?
        return image_html if is_image?
        return Onebox::Helpers.video_placeholder_html if is_video? || is_card?
        return Onebox::Helpers.generic_placeholder_html if is_embedded?
        to_html
      end

      def verified_data
        data
      end

      def data
        @data ||=
          begin
            html_entities = HTMLEntities.new
            d = { link: link }.merge(raw)

            d[:title] = (
              if d[:title].present?
                html_entities.decode(Onebox::Helpers.truncate(d[:title], 80))
              else
                nil
              end
            )

            d[:description] ||= d[:summary]
            if d[:description].present?
              d[:description] = html_entities.decode(Onebox::Helpers.truncate(d[:description], 250))
            end

            if d[:site_name].present?
              d[:domain] = html_entities.decode(Onebox::Helpers.truncate(d[:site_name], 80))
            elsif d[:domain].present?
              d[:domain] = "http://#{d[:domain]}" unless d[:domain] =~ %r{^https?://}
              d[:domain] = begin
                URI(d[:domain]).host.to_s.sub(/^www\./, "")
              rescue StandardError
                nil
              end
            end

            # prefer secure URLs
            d[:image] = d[:image_secure_url] || d[:image_url] || d[:thumbnail_url] || d[:image]
            d[:image] = Onebox::Helpers.get_absolute_image_url(d[:image], @url)
            d[:image] = Onebox::Helpers.normalize_url_for_output(html_entities.decode(d[:image]))
            d[:image] = nil if d[:image].blank?

            d[:video] = d[:video_secure_url] || d[:video_url] || d[:video]
            d[:video] = nil if d[:video].blank?

            d[:published_time] = d[:article_published_time] if d[:article_published_time].present?

            if d[:published_time].present?
              d[:article_published_time] = Time.parse(d[:published_time]).strftime("%-d %b %y")
              d[:article_published_time_title] = Time.parse(d[:published_time]).strftime(
                "%I:%M%p - %d %B %Y",
              )
            end

            # Twitter labels
            if d[:label1].present? && d[:data1].present? &&
                 !!AllowlistedGenericOnebox.allowed_twitter_labels.find { |l|
                   d[:label1] =~ /#{l}/i
                 }
              d[:label_1] = Onebox::Helpers.truncate(d[:label1])
              d[:data_1] = Onebox::Helpers.truncate(d[:data1])
            end
            if d[:label2].present? && d[:data2].present? &&
                 !!AllowlistedGenericOnebox.allowed_twitter_labels.find { |l|
                   d[:label2] =~ /#{l}/i
                 }
              if d[:label_1].blank?
                d[:label_1] = Onebox::Helpers.truncate(d[:label2])
                d[:data_1] = Onebox::Helpers.truncate(d[:data2])
              else
                d[:label_2] = Onebox::Helpers.truncate(d[:label2])
                d[:data_2] = Onebox::Helpers.truncate(d[:data2])
              end
            end

            if d[:label_1].blank? && d[:price_amount].present? && d[:price_currency].present?
              d[:label_1] = "Price"
              d[:data_1] = Onebox::Helpers.truncate(
                "#{d[:price_currency].strip} #{d[:price_amount].strip}",
              )
            end

            skip_missing_tags = %i[video description]
            d.each do |k, v|
              next if skip_missing_tags.include?(k)
              if v == nil || v == ""
                errors[k] ||= []
                errors[k] << "is blank"
              end
            end

            d
          end
      end

      private

      def rewrite_https(html)
        return unless html
        if AllowlistedGenericOnebox.host_matches(uri, AllowlistedGenericOnebox.rewrites)
          html = html.gsub("http://", "https://")
        end
        html
      end

      def generic_html
        return article_html if is_article? || force_article_html?
        return video_html if is_video?
        return image_html if is_image?
        return embedded_html if is_embedded?
        return card_html if is_card?

        article_html if has_text? || is_image_article?
      end

      def is_card?
        data[:card] == "player" && data[:player] =~ URI.regexp &&
          options[:allowed_iframe_regexes]&.any? { |r| data[:player] =~ r }
      end

      def is_article?
        (data[:type] =~ /article/ || data[:asset_type] =~ /article/) && has_text?
      end

      def has_text?
        has_title?
      end

      def has_title?
        data[:title].present?
      end

      def is_image_article?
        has_title? && has_image?
      end

      def is_image?
        data[:type] =~ /photo|image/ && data[:type] !~ /photostream/ && has_image?
      end

      def has_image?
        data[:image].present?
      end

      def is_video?
        # Many sites include 'videos' with text/html types (i.e. iframes)
        data[:type] =~ %r{^video[/\.]} && data[:video_type] == "video/mp4" && data[:video].present?
      end

      def is_embedded?
        return false if data[:html].blank?
        return true if trusted_html_provider?

        iframes = Nokogiri::HTML5.fragment(data[:html]).css("iframe")
        iframes.present? &&
          iframes.all? do |iframe|
            options[:allowed_iframe_regexes]&.any? { |regex| iframe["src"] =~ regex }
          end
      end

      def trusted_html_provider?
        provider_hosts = AllowlistedGenericOnebox.html_providers[data[:provider_name]]
        !!provider_hosts && AllowlistedGenericOnebox.host_matches(uri, provider_hosts)
      end

      def force_article_html?
        AllowlistedGenericOnebox.host_matches(uri, AllowlistedGenericOnebox.article_html_hosts) &&
          (has_text? || is_image_article?)
      end

      def card_html
        escaped_url = ::Onebox::Helpers.normalize_url_for_output(data[:player])

        <<~HTML
        <iframe src="#{escaped_url}"
                width="#{ERB::Util.html_escape(data[:player_width] || "100%")}"
                height="#{ERB::Util.html_escape(data[:player_height])}"
                scrolling="no"
                frameborder="0">
        </iframe>
        HTML
      end

      def article_html
        if data[:image]
          data[:thumbnail_width] ||= data[:image_width] || data[:width]
          data[:thumbnail_height] ||= data[:image_height] || data[:height]
        end

        layout.to_html
      end

      def image_html
        return if data[:image].blank?

        escaped_src = ::Onebox::Helpers.normalize_url_for_output(data[:image])

        alt = data[:description] || data[:title]
        width = data[:image_width] || data[:thumbnail_width] || data[:width]
        height = data[:image_height] || data[:thumbnail_height] || data[:height]

        "<img src='#{escaped_src}' alt='#{ERB::Util.html_escape(alt)}' width='#{ERB::Util.html_escape(width)}' height='#{ERB::Util.html_escape(height)}' class='onebox'>"
      end

      def video_html
        escaped_video_src = ::Onebox::Helpers.normalize_url_for_output(data[:video])
        escaped_image_src = ::Onebox::Helpers.normalize_url_for_output(data[:image])

        <<-HTML
          <video
            title='#{ERB::Util.html_escape(data[:title])}'
            width='#{ERB::Util.html_escape(data[:video_width])}'
            height='#{ERB::Util.html_escape(data[:video_height])}'
            style='max-width:100%'
            poster='#{escaped_image_src}'
            controls=''
          >
            <source src='#{escaped_video_src}'>
          </video>
        HTML
      end

      def embedded_html
        fragment = Nokogiri::HTML5.fragment(data[:html])
        if trusted_html_provider?
          fragment.css("img").each { |img| img["class"] = "thumbnail" }
          return fragment.to_html
        end

        fragment
          .css("iframe")
          .map do |source|
            attributes = source.to_h.slice("src", "height", "title", "allowfullscreen")
            iframe = fragment.document.create_element("iframe", attributes)
            iframe["width"] = data[:width] || "100%"
            iframe["height"] = data[:height] if data[:height].present?
            iframe["scrolling"] = "no"
            iframe["frameborder"] = "0"
            iframe.to_html
          end
          .join
      end
    end
  end
end
