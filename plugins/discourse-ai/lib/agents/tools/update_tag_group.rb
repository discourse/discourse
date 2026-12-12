# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class UpdateTagGroup < TagGroupTool
        def self.name
          "discourse_update_tag_group"
        end

        def self.translation_key
          "update_tag_group"
        end

        def self.signature
          signature_from_schema(
            description: "Update supplied fields of a tag group.",
            input_schema: DiscourseMcp::Tools::UpdateTagGroup::INPUT_SCHEMA,
          )
        end

        def validation_error
          error = super
          return error if error

          with_group_administration do |guardian, args|
            tag_group!(guardian, args.fetch("tag_group_id"))
            update_attributes!(args)
            nil
          end
        end

        def invoke
          with_group_administration do |guardian, args|
            group = tag_group!(guardian, args.fetch("tag_group_id"))
            attributes = update_attributes!(args)
            unless TagGroupUpdater.update(guardian, group, attributes, partial: true)
              return error_response(group.errors.full_messages.to_sentence)
            end

            tag_group_result(group.reload)
          end
        end

        private

        def update_attributes!(args)
          attributes = tag_group_attributes(args)
          if attributes.empty?
            raise TagGroupUpdater::InvalidToolAttributes,
                  I18n.t("mcp.errors.tag_group_update_required")
          end
          attributes
        end
      end
    end
  end
end
