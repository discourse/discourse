# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class SetSlowMode < Tool
        def self.signature
          {
            name: name,
            description:
              "Enables or disables slow mode on a topic. Slow mode limits how frequently users can post, and can optionally restrict replies to specific groups and display a Markdown notice.",
            parameters: [
              {
                name: "topic_id",
                description: "The ID of the topic",
                type: "integer",
                required: true,
              },
              {
                name: "slow_mode_seconds",
                description: "Number of seconds between posts. Set to 0 to disable slow mode.",
                type: "integer",
                required: true,
              },
              {
                name: "duration_hours",
                description:
                  "Number of hours until slow mode automatically expires. Omit for no expiration.",
                type: "integer",
              },
              {
                name: "allowed_groups",
                description:
                  "Optional list of group names allowed to reply while slow mode is on (for example `trust_level_1` or a custom group name). Omit or pass an empty list to allow everyone who can normally post. Staff can always reply.",
                type: "array",
                item_type: "string",
              },
              {
                name: "notice",
                description:
                  "Optional Markdown notice shown at the top of the topic explaining why slow mode is on.",
                type: "string",
              },
              {
                name: "reason",
                description: "Short explanation of why slow mode is being set",
                type: "string",
                required: true,
              },
            ],
          }
        end

        def self.name
          "set_slow_mode"
        end

        def self.requires_approval?
          true
        end

        def invoke
          topic = Topic.find_by(id: parameters[:topic_id])
          if !topic
            return error_response(I18n.t("discourse_ai.ai_bot.set_slow_mode.errors.not_found"))
          end

          if !guardian.can_moderate?(topic)
            return error_response(I18n.t("discourse_ai.ai_bot.set_slow_mode.errors.not_allowed"))
          end

          if reason.blank?
            return error_response(I18n.t("discourse_ai.ai_bot.set_slow_mode.errors.no_reason"))
          end

          enabled = parameters[:slow_mode_seconds].to_i > 0

          enabled_until = nil
          if enabled && parameters[:duration_hours].present?
            duration_hours = Integer(parameters[:duration_hours], exception: false)
            if !duration_hours || duration_hours <= 0
              return(
                error_response(I18n.t("discourse_ai.ai_bot.set_slow_mode.errors.invalid_duration"))
              )
            end
            enabled_until = duration_hours.hours.from_now.iso8601
          end

          requested_group_names =
            Array
              .wrap(parameters[:allowed_groups])
              .filter_map { |group_name| group_name.to_s.strip.delete_prefix("@").presence }
              .uniq(&:downcase)

          allowed_group_ids = []
          if enabled && requested_group_names.present?
            visible_groups_by_name =
              Group
                .visible_groups(guardian.user)
                .where("LOWER(name) IN (?)", requested_group_names.map(&:downcase))
                .pluck(:name, :id)
                .to_h { |group_name, group_id| [group_name.downcase, group_id] }

            missing_group_names =
              requested_group_names.reject do |group_name|
                visible_groups_by_name.key?(group_name.downcase)
              end

            if missing_group_names.present?
              return(
                error_response(
                  I18n.t(
                    "discourse_ai.ai_bot.set_slow_mode.errors.invalid_groups",
                    groups: missing_group_names.join(", "),
                  ),
                )
              )
            end

            allowed_group_ids =
              requested_group_names.map { |group_name| visible_groups_by_name[group_name.downcase] }
          end

          response = nil
          Topic::SetSlowMode.call(
            params: {
              topic_id: topic.id,
              seconds: parameters[:slow_mode_seconds],
              enabled_until:,
              allowed_group_ids:,
              notice: parameters[:notice],
            },
            guardian:,
          ) do
            on_success do
              response = {
                status: "success",
                message: I18n.t("discourse_ai.ai_bot.set_slow_mode.success"),
              }
            end
            on_failed_contract do |contract|
              response = error_response(contract.errors.full_messages.to_sentence)
            end
            on_model_not_found(:topic) do
              response =
                error_response(I18n.t("discourse_ai.ai_bot.set_slow_mode.errors.not_found"))
            end
            on_failed_policy(:can_moderate_topic) do
              response =
                error_response(I18n.t("discourse_ai.ai_bot.set_slow_mode.errors.not_allowed"))
            end
            on_failed_policy(:can_edit_existing_rules) do
              response =
                error_response(I18n.t("discourse_ai.ai_bot.set_slow_mode.errors.not_allowed"))
            end
            on_failed_policy(:allowed_groups_valid) do
              response =
                error_response(
                  I18n.t(
                    "discourse_ai.ai_bot.set_slow_mode.errors.invalid_groups",
                    groups: requested_group_names.join(", "),
                  ),
                )
            end
            on_failure do
              response = error_response(I18n.t("discourse_ai.ai_bot.set_slow_mode.errors.failed"))
            end
          end

          response
        end

        def description_args
          { topic_id: parameters[:topic_id], slow_mode_seconds: parameters[:slow_mode_seconds] }
        end
      end
    end
  end
end
