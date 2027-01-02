# frozen_string_literal: true

module Email
  # Builds the palette used by the dark mode styles injected into emails
  # (see EmailHelper#dark_mode_styles). Colors are derived from the site's
  # dark color scheme when one is configured, so admins who customize their
  # scheme get matching dark mode emails. Falls back to the built-in palette
  # when there is no dark scheme.
  class DarkModePalette
    FALLBACK = {
      page: "151515",
      body: "222222",
      text: "dddddd",
      border: "454545",
      surface: "323232",
      accent: "062e3d",
    }.freeze

    # A lightened version of the default email_link_color (#006699), which
    # is hard to read on dark backgrounds.
    FALLBACK_LINK_LIGHTEN = 0.4

    def self.colors(user: nil)
      new(user: user).colors
    end

    def initialize(user: nil)
      @user = user
    end

    def colors
      resolved = scheme&.resolved_colors
      return FALLBACK.merge(link: lightened_default_link) if resolved.blank?

      primary = resolved["primary"]
      secondary = resolved["secondary"]
      tertiary = resolved["tertiary"]

      {
        page: ColorMath.scale_color_lightness(secondary, -0.3),
        body: secondary,
        text: primary,
        # Mirrors the $primary-low-mid, $primary-low and $tertiary-low
        # transformations in color_transformations.scss
        border: ColorMath.dark_light_diff(primary, secondary, 0.70, -0.45),
        surface: ColorMath.dark_light_diff(primary, secondary, 0.90, -0.78),
        # Tertiary is already designed to be readable on this scheme's
        # dark backgrounds, so it is used as-is for links.
        link: tertiary,
        accent: ColorMath.dark_light_diff(tertiary, secondary, 0.85, -0.65),
      }
    end

    private

    def lightened_default_link
      ColorMath.scale_color_lightness(
        SiteSetting.email_link_color.delete_prefix("#"),
        FALLBACK_LINK_LIGHTEN,
      ).delete_prefix("#")
    end

    def scheme
      @scheme ||=
        begin
          scheme_id = @user&.user_option&.dark_scheme_id
          scheme_id ||= Theme.where(id: SiteSetting.default_theme_id).first&.dark_color_scheme_id
          ColorScheme.find_by(id: scheme_id) if scheme_id
        end
    end
  end
end
