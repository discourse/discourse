# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class Option
        attr_reader :tool, :name, :type, :values, :default

        def initialize(tool:, name:, type:, values: nil, default: nil)
          @tool = tool
          @name = name.to_s
          @type = type
          @values = values
          @default = default
        end

        def localized_name
          I18n.t("discourse_ai.ai_bot.tool_options.#{tool_key}.#{name}.name")
        end

        def localized_description
          I18n.t("discourse_ai.ai_bot.tool_options.#{tool_key}.#{name}.description")
        end

        private

        def tool_key
          (tool.respond_to?(:translation_key) && tool.translation_key) || tool.signature[:name]
        end
      end
    end
  end
end
