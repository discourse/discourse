# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListThemes < SiteAdministrationReadTool
        def self.name
          "discourse_list_themes"
        end

        def self.translation_key
          "list_themes"
        end

        def self.signature
          signature_from_schema(
            description: "List installed themes and theme components.",
            input_schema: DiscourseMcp::Tools::ListThemes::INPUT_SCHEMA,
          )
        end

        def invoke
          read_as_admin do |guardian, args|
            offset = args.fetch("offset", 0)
            limit = args.fetch("limit", 30)
            page = ThemeAdministration.list(guardian:, offset:, limit:)
            {
              themes:
                page.themes.map do |theme|
                  {
                    id: theme.id,
                    name: theme.name,
                    component: theme.component,
                    enabled: theme.enabled,
                    default: theme.default?,
                    remote_theme_id: theme.remote_theme_id,
                  }
                end,
              has_more: page.has_more,
              next_offset: (offset + limit if page.has_more),
            }
          end
        end
      end
    end
  end
end
