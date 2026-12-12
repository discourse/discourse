# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class CreateGroup < GroupAdministrationTool
        def self.name
          "discourse_create_group"
        end

        def self.translation_key
          "create_group"
        end

        def self.mandatory_approval?
          true
        end

        def self.signature
          signature_from_schema(
            description: "Create a group with the supplied settings.",
            input_schema: DiscourseMcp::Tools::CreateGroup::INPUT_SCHEMA,
          )
        end

        def invoke
          administer_groups do |guardian, args|
            created = nil
            message = nil
            Groups::Create.call(guardian:, params: args.symbolize_keys) do
              on_success { |group:| created = group }
              on_failed_policy(:can_create_group) { raise Discourse::InvalidAccess }
              on_failed_policy(:can_request_access) do
                message = I18n.t("groups.errors.cant_allow_membership_requests")
              end
              on_failed_contract { |contract| message = contract.errors.full_messages.to_sentence }
              on_model_errors(:group) { |group:| message = group.errors.full_messages.to_sentence }
            end

            unless created
              return error_response(message.presence || I18n.t("mcp.errors.group_create_failed"))
            end

            { id: created.id, name: created.name, full_name: created.full_name }
          end
        end
      end
    end
  end
end
