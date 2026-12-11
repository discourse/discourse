# frozen_string_literal: true

module DiscourseMcp
  module Tools
    class GetSetupGuide
      REQUIRED_SCOPES = [Scopes::SITE_SETTINGS_READ].freeze
      THEME_SCOPES = [Scopes::THEMES_READ].freeze
      CATEGORY_SCOPES = [Scopes::CONTENT_READ, Scopes::CATEGORIES_READ].freeze
      TOPIC_SCOPES = [Scopes::CONTENT_READ].freeze
      INPUT_SCHEMA = SchemaDefinition::EMPTY_INPUT
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          guide_version: SchemaDefinition.integer,
          guide: SchemaDefinition.string,
          site: SchemaDefinition::OBJECT,
        )

      def self.call(arguments:, request_context:)
        guardian = request_context.guardian
        result =
          SiteSetupGuide.read(
            guardian:,
            include_themes: request_context.has_scopes?(THEME_SCOPES),
            include_categories: request_context.has_scopes?(CATEGORY_SCOPES),
            include_topics: request_context.has_scopes?(TOPIC_SCOPES),
          )
        site = result.fetch(:site)
        site[:tools] = Catalog.new(request_context:).list(:tool).map(&:identifier)
        AdminOnboarding.complete_step(UserHistory::ADMIN_ONBOARDING_AGENT_STEP, guardian.user)

        {
          content: [
            { type: "text", text: result.fetch(:guide) },
            {
              type: "text",
              text: JSON.generate(guide_version: result.fetch(:guide_version), site:),
            },
          ],
          structuredContent: result,
          isError: false,
        }
      end
    end
  end
end
