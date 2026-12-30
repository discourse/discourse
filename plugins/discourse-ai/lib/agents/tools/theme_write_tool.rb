# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ThemeWriteTool < McpWriteTool
        MCP_CONFIRMATION_FIELDS = %w[
          confirm
          confirm_external_code
          confirm_replace
          confirm_run_migrations
          expected_name
          expected_remote_url
        ].freeze

        def self.authorized_guardian?(guardian)
          guardian.is_admin?
        end

        # Theme management is admin-only.
        def self.reviewable_by_moderator?
          false
        end

        REDACTED_MARKER = /\A\[FILTERED(?:: \d+ bytes, sha256:[0-9a-f]{12})?\]\z/

        def self.redacted_approval_parameters
          %w[archive_data file_data remote_url expected_remote_url]
        end

        def self.redact_approval_parameter(key, value)
          return super if !redacted_approval_parameters.include?(key.to_s) || value.blank?

          raw = value.to_s
          return sanitize_remote_url(raw) if %w[remote_url expected_remote_url].include?(key.to_s)
          return raw if raw.match?(REDACTED_MARKER)

          decoded = Base64.strict_decode64(raw)
          "[FILTERED: #{decoded.bytesize} bytes, sha256:#{Digest::SHA256.hexdigest(decoded).first(12)}]"
        rescue ArgumentError
          "[FILTERED]"
        end

        def self.sanitize_remote_url(value)
          uri = URI.parse(value.strip)
          return value if uri.userinfo.blank?

          uri.userinfo = "FILTERED"
          uri.to_s
        rescue URI::InvalidURIError, URI::InvalidComponentError
          value.include?("@") ? "[FILTERED]" : value
        end

        def approval_parameters
          [theme_label, *super].compact
        end

        def description_args
          {
            theme_id: parameters[:theme_id],
            name: parameters[:name],
            filename: parameters[:filename],
            target_locale: parameters[:locale],
            action: parameters[:action],
          }
        end

        private

        def check(arguments, guardian)
          theme_id = arguments["theme_id"] || arguments["replace_theme_id"]
          DiscourseMcp::Tools::ThemeManagementSupport.find!(guardian, theme_id) if theme_id.present?
          nil
        end

        def theme_label
          theme_id = parameters[:theme_id] || parameters[:replace_theme_id]
          return if theme_id.blank?
          return if !self.class.authorized_guardian?(actor_guardian)

          theme = ::Theme.find_by(id: theme_id)
          return if !theme

          { label: "theme", value: "#{theme.name} (##{theme.id})" }
        end

        def not_allowed_message
          I18n.t("discourse_ai.ai_bot.themes.errors.write_not_allowed")
        end
      end
    end
  end
end
