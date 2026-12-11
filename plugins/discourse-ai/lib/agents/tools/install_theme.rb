# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class InstallTheme < ThemeAdministrationTool
        def self.name
          "discourse_install_theme"
        end

        def self.translation_key
          "install_theme"
        end

        def self.signature
          signature_from_schema(
            description: "Install an approved theme from a public repository or an archive.",
            input_schema: DiscourseMcp::Tools::InstallTheme::INPUT_SCHEMA,
          )
        end

        def invoke
          administer_theme do |guardian, args|
            if args.key?("remote_url")
              ThemeAdministration.ensure_public_repository!(args["remote_url"])
            end
            theme = ThemeAdministration.install!(guardian:, source_options: args)
            {
              theme: theme_summary(theme),
              skipped_component_count: Array(theme.skipped_child_components).size,
            }
          end
        end
      end
    end
  end
end
