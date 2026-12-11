# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class CreateTagGroup < TagGroupTool
        def self.name
          "discourse_create_tag_group"
        end

        def self.translation_key
          "create_tag_group"
        end

        def self.signature
          signature_from_schema(
            description: "Create a tag group with its tags and group permissions.",
            input_schema: DiscourseMcp::Tools::CreateTagGroup::INPUT_SCHEMA,
          )
        end

        def invoke
          with_group_administration do |guardian, args|
            group = TagGroupCreator.create(guardian, tag_group_attributes(args))
            return error_response(group.errors.full_messages.to_sentence) unless group.persisted?

            tag_group_result(group)
          end
        end
      end
    end
  end
end
