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

        def execute_approval_in_background?
          true
        end

        def validation_error
          error = super
          return error if error

          administer_theme do |_guardian, args|
            if ThemeAdministration.install_source!(args) == "remote_url"
              ThemeAdministration.ensure_public_repository!(args["remote_url"])
              @approved_repository = args.slice("remote_url", "branch")
            else
              @archive =
                ThemeAdministration.inspect_archive!(
                  args.fetch("archive_data"),
                  args.fetch("filename", ""),
                )
            end
            nil
          end
        end

        def parameters_for_approval
          if @approved_repository
            return(
              super.merge(repository_approval: repository_approval_notice(@approved_repository))
            )
          end
          return super if !@archive

          super.except(:archive_data, "archive_data").merge(
            approval_archive_data: parameters[:archive_data] || parameters["archive_data"],
            archive_sha256: @archive.fetch(:sha256),
            archive_files: @archive.fetch(:files),
          )
        end

        def parameters_for_history
          AiToolAction.public_parameters(parameters_for_approval)
        end

        def approval_parameters
          entries = super
          return entries + [repository_approval_entry(@approved_repository)] if @approved_repository
          return entries if !@archive

          entries +
            [
              {
                label: I18n.t("discourse_ai.ai_bot.chat_tool_approval.archive_digest"),
                value: @archive.fetch(:sha256),
              },
              {
                label: I18n.t("discourse_ai.ai_bot.chat_tool_approval.archive_files"),
                value: @archive.fetch(:files).join("\n"),
              },
            ]
        end

        def invoke
          administer_theme do |guardian, args|
            if args.key?("remote_url")
              ThemeAdministration.ensure_public_repository!(args["remote_url"])
              ensure_mutable_repository_approved!
            end
            expected_sha256 = parameters[:archive_sha256]
            if context.reviewable_id && args["archive_data"].present? && expected_sha256.blank?
              raise ThemeAdministration::Failure.new(:theme_archive_changed)
            end
            theme =
              ThemeAdministration.install!(
                guardian:,
                source_options: args,
                expected_archive_sha256: expected_sha256,
              )
            {
              theme: theme_summary(theme),
              skipped_component_count: Array(theme.skipped_child_components).size,
            }
          end
        end

        private

        def schema_arguments!(arguments = parameters)
          return super unless context.reviewable_id

          public_arguments =
            arguments.except(
              :approval_archive_data,
              :archive_sha256,
              :archive_files,
              :repository_approval,
            )
          if arguments.key?(:approval_archive_data)
            public_arguments =
              public_arguments.merge(archive_data: arguments.fetch(:approval_archive_data))
          end
          super(public_arguments)
        end
      end
    end
  end
end
