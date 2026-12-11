# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class SyncRemoteTheme < ThemeAdministrationTool
        def self.name
          "discourse_sync_remote_theme"
        end

        def self.translation_key
          "sync_remote_theme"
        end

        def self.signature
          signature_from_schema(
            description: "Check or update a theme from a public repository after approval.",
            input_schema: DiscourseMcp::Tools::SyncRemoteTheme::INPUT_SCHEMA,
          )
        end

        def invoke
          administer_theme do |guardian, args|
            result =
              ThemeAdministration.synchronize_remote!(
                guardian:,
                theme_id: args.fetch("theme_id"),
                options: args.except("theme_id"),
                public_repository_only: true,
              )
            {
              theme: theme_summary(result.theme),
              local_version: result.remote.local_version,
              remote_version: result.remote.remote_version,
              skipped_component_count: result.remote.skipped_child_components.size,
            }
          end
        end
      end
    end
  end
end
