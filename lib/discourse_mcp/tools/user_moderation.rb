# frozen_string_literal: true

module DiscourseMcp
  module Tools
    module UserModerationSupport
      MAX_DURATION_DAYS = 36_500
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

      PERMISSIONS = {
        "suspend" => :can_suspend?,
        "unsuspend" => :can_unsuspend?,
        "silence" => :can_silence_user?,
        "unsilence" => :can_unsilence_user?,
      }.freeze

      module_function

      def call(arguments, request_context, operation)
        ToolHelpers.text_and_structured(
          execute!(
            arguments,
            guardian: request_context.guardian,
            operation: operation,
            require_confirmation: true,
          ),
        )
      end

      def check!(arguments, guardian:, operation:, require_confirmation: false)
        guardian.ensure_is_staff!
        username = arguments["username"]
        user = username.is_a?(String) ? User.find_by_username(username) : nil
        raise ToolError, I18n.t("mcp.errors.moderation_user_not_found") unless user
        permission = PERMISSIONS.fetch(operation)
        if require_confirmation && arguments["confirm"] != true
          raise ToolError, I18n.t("mcp.errors.moderation_confirmation_required")
        end
        raise Discourse::InvalidAccess unless guardian.public_send(permission, user)
        user
      end

      def execute!(
        arguments,
        guardian:,
        operation:,
        require_confirmation: false,
        reviewable_id: nil
      )
        user = check!(arguments, guardian:, operation:, require_confirmation:)
        permission = PERMISSIONS.fetch(operation)

        user.with_lock(requires_new: true) do
          raise Discourse::InvalidAccess unless guardian.public_send(permission, user)
          before = state(user)
          if %w[suspend silence].include?(operation)
            apply_restriction(user, guardian, arguments, operation)
          elsif operation == "unsuspend"
            UserSuspender.unsuspend(user, by_user: guardian.user, reviewable_id:) if user.suspended?
          elsif user.silenced?
            unsilence_opts = reviewable_id ? { reviewable_id: } : {}
            UserSilencer.unsilence(user, guardian.user, unsilence_opts)
          end
          user.reload
          verified =
            (
              if operation.start_with?("un")
                !user.public_send(operation == "unsuspend" ? :suspended? : :silenced?)
              else
                user.public_send(operation == "suspend" ? :suspended? : :silenced?)
              end
            )
          raise ToolError, I18n.t("mcp.errors.moderation_operation_failed") unless verified

          after = state(user)
          {
            operation: operation,
            changed: before != after,
            user: after,
            actor: {
              id: guardian.user.id,
              username: guardian.user.username,
            },
          }
        end
      rescue ActiveRecord::RecordInvalid => e
        raise ToolError,
              e.record.errors.full_messages.to_sentence.presence ||
                I18n.t("mcp.errors.moderation_operation_failed")
      end

      def state(user)
        {
          id: user.id,
          username: user.username,
          suspended: user.suspended?,
          suspended_at: user.suspended_at&.iso8601,
          suspended_till: user.suspended_till&.iso8601,
          silenced: user.silenced?,
          silenced_at: user.silenced_at&.iso8601,
          silenced_till: user.silenced_till&.iso8601,
        }
      end

      def apply_restriction(user, guardian, arguments, operation)
        days = arguments["duration_days"]
        reason = arguments["reason"].to_s.strip
        unless days.is_a?(Integer) && days.between?(1, MAX_DURATION_DAYS) && reason.present? &&
                 reason.length <= 300
          raise ToolError,
                I18n.t("mcp.errors.moderation_invalid_duration_reason", max: MAX_DURATION_DAYS)
        end
        service = operation == "suspend" ? User::Suspend : User::Silence
        until_key = operation == "suspend" ? :suspend_until : :silenced_till
        result =
          service.call(
            guardian: guardian,
            params: {
              :user_id => user.id,
              :reason => reason,
              :message => arguments["message"],
              until_key => days.days.from_now,
            },
            options: {
              raise_on_failure: true,
            },
          )
        return if result.success?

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

      def self.check!(arguments, guardian:)
        UserModerationSupport.check!(arguments, guardian:, operation: "unsuspend")
      end

      def self.unsuspend!(arguments, guardian:, reviewable_id: nil)
        UserModerationSupport.execute!(arguments, guardian:, operation: "unsuspend", reviewable_id:)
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

      def self.check!(arguments, guardian:)
        UserModerationSupport.check!(arguments, guardian:, operation: "unsilence")
      end

      def self.unsilence!(arguments, guardian:, reviewable_id: nil)
        UserModerationSupport.execute!(arguments, guardian:, operation: "unsilence", reviewable_id:)
      end
    end
  end
end
