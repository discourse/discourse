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

        def execute_approval_in_background?
          true
        end

        def validation_error
          error = super
          return error if error

          administer_theme do |guardian, args|
            @approved_source =
              ThemeAdministration.approved_remote_source!(
                guardian:,
                theme_id: args.fetch("theme_id"),
              )
            if args.key?("expected_remote_url") &&
                 args["expected_remote_url"] != @approved_source["remote_url"]
              raise ThemeAdministration::Failure.new(:theme_remote_mismatch)
            end
            nil
          end
        end

        def parameters_for_approval
          saved = super.merge(approval_remote_source: @approved_source)
          if @approved_source && parameters[:action] == "update"
            saved[:repository_approval] = repository_approval_notice(@approved_source)
          end
          saved
        end

        def approval_parameters
          source = (@approved_source || {}).slice("remote_url", "branch")
          entries = super + source.map { |label, value| { label:, value: value.to_s } }
          if @approved_source && parameters[:action] == "update"
            entries << repository_approval_entry(@approved_source)
          end
          entries
        end

        def invoke
          administer_theme do |guardian, args|
            expected_source = parameters[:approval_remote_source]
            if context.reviewable_id && expected_source.blank?
              raise ThemeAdministration::Failure.new(:theme_source_changed)
            end
            ensure_mutable_repository_approved! if args["action"] == "update"
            result =
              ThemeAdministration.synchronize_remote!(
                guardian:,
                theme_id: args.fetch("theme_id"),
                options: args.except("theme_id"),
                public_repository_only: true,
                expected_source:,
              )
            {
              theme: theme_summary(result.theme),
              local_version: result.remote.local_version,
              remote_version: result.remote.remote_version,
              skipped_component_count: result.remote.skipped_child_components.size,
            }
          end
        end

        private

        def schema_arguments!(arguments = parameters)
          return super unless context.reviewable_id

          super(
            arguments.except(
              :approval_remote_source,
              "approval_remote_source",
              :repository_approval,
              "repository_approval",
            ),
          )
        end
      end
    end
  end
end
