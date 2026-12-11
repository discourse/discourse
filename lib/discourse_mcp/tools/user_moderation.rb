# frozen_string_literal: true

module DiscourseMcp
  module Tools
    module UserModerationSupport
      MAX_DURATION_DAYS = UserModerationActions::MAX_DURATION_DAYS
      RESTRICTION_INPUT_PROPERTIES = {
        username: SchemaDefinition.string(min_length: 1, max_length: 255),
        confirm: {
          type: "boolean",
          const: true,
          description:
            "Caller attests this specific moderation action was requested. This argument is not an interactive approval flow.",
        },
      }.freeze
      CLEAR_RESTRICTION_INPUT_SCHEMA =
        SchemaDefinition.object(**RESTRICTION_INPUT_PROPERTIES).freeze
      SET_RESTRICTION_INPUT_SCHEMA =
        SchemaDefinition.object(
          optional: %w[message],
          **RESTRICTION_INPUT_PROPERTIES,
          duration_days: SchemaDefinition.integer(minimum: 1, maximum: MAX_DURATION_DAYS),
          reason: SchemaDefinition.string(min_length: 1, max_length: 300),
          message:
            SchemaDefinition.string(
              max_length: 2000,
              description:
                "Optional explanation for the user. Standard site moderation notices and audit logging still apply.",
            ),
        ).freeze
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          operation: SchemaDefinition.string,
          changed: SchemaDefinition::BOOLEAN,
          user: SchemaDefinition::OBJECT,
          actor: SchemaDefinition::OBJECT,
        )

      module_function

      def call(arguments, request_context, operation)
        guardian = request_context.guardian
        guardian.ensure_is_staff!
        user = User.find_by_username(arguments.fetch("username"))
        raise ToolError, I18n.t("mcp.errors.moderation_user_not_found") unless user
        unless arguments["confirm"] == true
          raise ToolError, I18n.t("mcp.errors.moderation_confirmation_required")
        end

        days = arguments["duration_days"]
        reason = arguments["reason"].to_s.strip
        if %w[suspend silence].include?(operation)
          unless days.is_a?(Integer) && days.between?(1, MAX_DURATION_DAYS) && reason.present? &&
                   reason.length <= 300
            raise ToolError,
                  I18n.t("mcp.errors.moderation_invalid_duration_reason", max: MAX_DURATION_DAYS)
          end
        end
        change =
          UserModerationActions.change(
            guardian:,
            user:,
            operation: operation.to_sym,
            duration_days: days,
            reason:,
            message: arguments["message"],
            raise_on_failure: true,
          )

        check_result!(change.service_result, operation)
        ToolHelpers.text_and_structured(
          operation:,
          changed: change.before != change.after,
          user:
            change.after.transform_values do |value|
              value.respond_to?(:iso8601) ? value.iso8601 : value
            end,
          actor: {
            id: guardian.user.id,
            username: guardian.user.username,
          },
        )
      rescue UserModerationActions::RestrictionNotApplied
        raise ToolError, I18n.t("mcp.errors.moderation_operation_failed")
      end

      def check_result!(result, operation)
        return if !result || result.success?

        permission = operation == "suspend" ? :can_suspend_all_users : :can_silence_all_users
        raise Discourse::InvalidAccess if result["result.policy.#{permission}"]&.failure?
        contract = result["result.contract.default"]
        raise ToolError, contract.errors.full_messages.to_sentence if contract&.failure?
        policy =
          result["result.policy.not_#{operation == "suspend" ? "suspended" : "silenced"}_already"]
        raise ToolError, policy.reason if policy&.failure? && policy.reason.present?
        raise ToolError, I18n.t("mcp.errors.moderation_operation_failed")
      end
    end

    class SuspendUser
      REQUIRED_SCOPES = [Scopes::MODERATION_WRITE].freeze
      INPUT_SCHEMA = UserModerationSupport::SET_RESTRICTION_INPUT_SCHEMA
      OUTPUT_SCHEMA = UserModerationSupport::OUTPUT_SCHEMA

      def self.call(arguments:, request_context:)
        UserModerationSupport.call(arguments, request_context, "suspend")
      end
    end

    class UnsuspendUser
      REQUIRED_SCOPES = [Scopes::MODERATION_WRITE].freeze
      INPUT_SCHEMA = UserModerationSupport::CLEAR_RESTRICTION_INPUT_SCHEMA
      OUTPUT_SCHEMA = UserModerationSupport::OUTPUT_SCHEMA

      def self.call(arguments:, request_context:)
        UserModerationSupport.call(arguments, request_context, "unsuspend")
      end
    end

    class SilenceUser
      REQUIRED_SCOPES = [Scopes::MODERATION_WRITE].freeze
      INPUT_SCHEMA = UserModerationSupport::SET_RESTRICTION_INPUT_SCHEMA
      OUTPUT_SCHEMA = UserModerationSupport::OUTPUT_SCHEMA

      def self.call(arguments:, request_context:)
        UserModerationSupport.call(arguments, request_context, "silence")
      end
    end

    class UnsilenceUser
      REQUIRED_SCOPES = [Scopes::MODERATION_WRITE].freeze
      INPUT_SCHEMA = UserModerationSupport::CLEAR_RESTRICTION_INPUT_SCHEMA
      OUTPUT_SCHEMA = UserModerationSupport::OUTPUT_SCHEMA

      def self.call(arguments:, request_context:)
        UserModerationSupport.call(arguments, request_context, "unsilence")
      end
    end
  end
end
