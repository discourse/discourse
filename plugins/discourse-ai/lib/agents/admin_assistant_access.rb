# frozen_string_literal: true

module DiscourseAi
  module Agents
    module AdminAssistantAccess
      Request = Data.define(:feature, :user, :phase)
      Result = Data.define(:allowed, :message)

      class Decision
        attr_reader :message

        def initialize
          @allowed = true
        end

        def allowed?
          @allowed
        end

        def deny!(message = nil)
          @allowed = false
          @message ||= message
          self
        end
      end

      def self.check(feature:, user:, phase:)
        decision = Decision.new
        request = Request.new(feature: feature, user: user, phase: phase)
        DiscoursePluginRegistry.apply_modifier(:admin_assistant_feature_access, decision, request)

        Result.new(allowed: decision.allowed?, message: decision.message)
      end

      # Names which of the given boolean settings are off, separating upcoming changes
      # because admins turn those on from a different page.
      def self.settings_off_text(setting_names)
        off = setting_names.map(&:to_sym).reject { SiteSetting.public_send(it) }
        upcoming, settings = off.partition { SiteSetting.upcoming_change_metadata.key?(it) }

        [[settings, "settings_off"], [upcoming, "upcoming_changes_off"]].filter_map do |names, key|
            next if names.empty?
            I18n.t(
              "discourse_ai.ai_bot.admin_assistant_access.#{key}",
              settings: names.map { "`#{it}`" }.join(", "),
            )
          end
          .join(" ")
      end
    end
  end
end
