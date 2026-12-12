# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class CategoryTool < Tool
        LEGACY_NAME = nil

        def self.name
          self::TOOL_IDENTIFIER
        end

        def self.translation_key
          self::LEGACY_NAME
        end

        def self.category_parameters(*fields)
          schema = self::INPUT_SCHEMA.deep_stringify_keys
          fields.map do |field|
            name = field.to_s
            property = schema.fetch("properties").fetch(name)
            {
              name:,
              **property.slice("type", "description").symbolize_keys,
              required: schema.fetch("required").include?(name),
            }
          end
        end

        private

        def category
          @category ||= Category.find_by(id: parameters[:category_id])
          @category if guardian.can_see_category?(@category)
        end
      end
    end
  end
end
