# frozen_string_literal: true

module DiscourseMcp
  module Tools
    class GetSetupGuide
      VERSION = 1
      GUIDE_PATH = File.expand_path("../guides/site_setup.md", __dir__)
      REQUIRED_SCOPES = [Scopes::SITE_SETTINGS_READ].freeze
      THEME_SCOPES = [Scopes::THEMES_READ].freeze
      CATEGORY_SCOPES = [Scopes::CONTENT_READ, Scopes::CATEGORIES_READ].freeze
      TOPIC_SCOPES = [Scopes::CONTENT_READ].freeze
      MAX_CATEGORIES = 100
      MAX_COLOR_PALETTES = 50
      MAX_TEXT_LENGTH = 500
      SEEDED_CATEGORY_SETTINGS = %i[
        general_category_id
        meta_category_id
        staff_category_id
        uncategorized_category_id
      ].freeze
      SEEDED_TOPIC_SETTINGS = {
        welcome: :welcome_topic_id,
        guidelines: :guidelines_topic_id,
        terms_of_service: :tos_topic_id,
        privacy_policy: :privacy_topic_id,
      }.freeze
      INPUT_SCHEMA = SchemaDefinition::EMPTY_INPUT
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          guide_version: SchemaDefinition.integer,
          guide: SchemaDefinition.string,
          site: SchemaDefinition::OBJECT,
        )

      def self.call(arguments:, request_context:)
        # Each part needs the scopes that the tools reading the same data need.
        result =
          read!(
            guardian: request_context.guardian,
            themes: request_context.has_scopes?(THEME_SCOPES),
            categories: request_context.has_scopes?(CATEGORY_SCOPES),
            topics: request_context.has_scopes?(TOPIC_SCOPES),
          )
        result[:site][:tools] = Catalog.new(request_context:).list(:tool).map(&:identifier)
        AdminOnboarding.complete_step(
          UserHistory::ADMIN_ONBOARDING_AGENT_STEP,
          request_context.guardian.user,
        )

        {
          content: [
            { type: "text", text: result[:guide] },
            { type: "text", text: JSON.generate(result.except(:guide)) },
          ],
          structuredContent: result,
          isError: false,
        }
      end

      # The caller adds the tools it can use to the site snapshot.
      def self.read!(guardian:, themes:, categories:, topics:)
        guardian.ensure_is_admin!

        {
          guide_version: VERSION,
          guide: File.read(GUIDE_PATH).gsub("{{base_url}}") { Discourse.base_url },
          site: site_snapshot(guardian:, themes:, categories:, topics:),
        }
      end

      def self.site_snapshot(guardian:, themes:, categories:, topics:)
        settings = {
          title: bounded(SiteSetting.title),
          site_description: bounded(SiteSetting.site_description),
          short_site_description: bounded(SiteSetting.short_site_description),
          default_locale: SiteSetting.default_locale,
          login_required: SiteSetting.login_required,
          invite_only: SiteSetting.invite_only,
          must_approve_users: SiteSetting.must_approve_users,
        }
        locale = SiteSetting.default_locale
        at_default =
          settings.keys.select do |name|
            SiteSetting.get(name) == SiteSetting.defaults.get(name, locale)
          end

        snapshot = {
          url: Discourse.base_url,
          settings:,
          settings_at_default: at_default.map(&:to_s),
          logo_uploaded:
            SiteSetting.logo.present? && SiteSetting.logo.id != SiteSetting.defaults[:logo].to_i,
        }

        if themes
          theme = Theme.find_by(id: SiteSetting.default_theme_id)
          snapshot[:default_theme] = theme && theme_json(theme)
          snapshot[:color_palettes] = color_palettes(theme)
        end
        snapshot[:categories] = category_list(guardian) if categories
        snapshot[:seeded_topics] = seeded_topics if topics

        snapshot
      end
      private_class_method :site_snapshot

      def self.theme_json(theme)
        {
          id: theme.id,
          name: bounded(theme.name),
          color_palette_id: theme.color_scheme_id,
          dark_color_palette_id: theme.dark_color_scheme_id,
        }
      end
      private_class_method :theme_json

      def self.color_palettes(theme)
        ColorScheme
          .where(theme_id: [nil, theme&.id].uniq)
          .order(:id)
          .limit(MAX_COLOR_PALETTES)
          .map { |palette| { id: palette.id, name: bounded(palette.name) } }
      end
      private_class_method :color_palettes

      def self.category_list(guardian)
        seeded_ids = SEEDED_CATEGORY_SETTINGS.map { |name| SiteSetting.get(name) }.to_set

        Category
          .secured(guardian)
          .includes(parent_category: :parent_category)
          .order(:id)
          .limit(MAX_CATEGORIES)
          .map do |category|
            {
              id: category.id,
              name: bounded(category.name),
              url: "#{Discourse.base_url_no_prefix}#{category.url}",
              security_url:
                "#{Discourse.base_url_no_prefix}#{category.slug_url_without_id}/edit/security",
              parent_category_id: category.parent_category_id,
              topic_count: category.topic_count,
              private: category.read_restricted,
              seeded: seeded_ids.include?(category.id),
            }
          end
      end
      private_class_method :category_list

      def self.seeded_topics
        SEEDED_TOPIC_SETTINGS.each_with_object({}) do |(key, setting_name), topics|
          topic = Topic.find_by(id: SiteSetting.get(setting_name))
          next if topic.blank?

          topics[key] = { topic_id: topic.id, title: bounded(topic.title), url: topic.url }
        end
      end
      private_class_method :seeded_topics

      def self.bounded(value)
        value.to_s.truncate(MAX_TEXT_LENGTH)
      end
      private_class_method :bounded
    end
  end
end
