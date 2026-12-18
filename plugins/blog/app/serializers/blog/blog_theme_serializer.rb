# frozen_string_literal: true

module ::Blog
  class BlogThemeSerializer < ApplicationSerializer
    STORED_ATTRIBUTES = [
      "id",
      "revision",
      "source",
      "locally_modified",
      "snapshot",
      *BlogTheme::FIELDS,
    ].freeze

    attributes(
      *STORED_ATTRIBUTES.map(&:to_sym),
      :assets,
      :preset,
      :description,
      :screenshot_light_url,
      :screenshot_dark_url,
      :preview_url,
    )

    # Themes are plugin store documents, not models.
    STORED_ATTRIBUTES.each { |attribute| define_method(attribute) { object[attribute] } }

    # Only activated copies carry a snapshot id.
    def include_snapshot?
      object.key?("snapshot")
    end

    # The files the theme brought with it, as paths under its assets folder.
    def assets
      object["assets"].to_h.keys.sort
    end

    def preset
      object["preset"] == true
    end

    def description
      object["description"]
    end

    def include_description?
      object["description"].present?
    end

    # An included design ships its screenshots; a custom theme can bring its own
    # among its assets.
    def screenshot_light_url
      object["screenshot_light_url"] || screenshots["light"]
    end

    def include_screenshot_light_url?
      screenshot_light_url.present?
    end

    def screenshot_dark_url
      object["screenshot_dark_url"] || screenshots["dark"]
    end

    def include_screenshot_dark_url?
      screenshot_dark_url.present?
    end

    def preview_url
      blog = @options[:blog] || Instance.default_blog
      ThemePreview.url(ThemePreview.token_for(object, blog:), blog:)
    end

    private

    def screenshots
      @screenshots ||= ThemeAssets.screenshot_urls(object)
    end
  end
end
