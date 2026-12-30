# frozen_string_literal: true

require "json"

module DiscourseAi
  module Agents
    module Tools
      class JavascriptEvaluator < Tool
        FUEL = 12_500_000_000
        MAX_MEMORY = 16.megabytes

        def self.signature
          {
            name: name,
            description: "Evaluates JavaScript code in a sandbox",
            parameters: [
              {
                name: "script",
                description: "The JavaScript code to evaluate",
                type: "string",
                required: true,
              },
            ],
          }
        end

        def self.name
          "javascript_evaluator"
        end

        def script
          parameters[:script].to_s
        end

        def max_memory
          @max_memory || MAX_MEMORY
        end

        def max_memory=(value)
          @max_memory = value
        end

        def invoke
          context = QuickRacer::Context.new(fuel: FUEL, max_memory: max_memory)

          # works around llms like anthropic loving console.log
          eval_script = <<~JS
            let console = {};
            console.log = function(val) {
              return val;
            };

            #{script}
          JS

          result = context.eval(eval_script)

          # only do special handling and truncating for long strings
          if result.to_s.length > 1000
            result = truncate(result.to_s, max_length: 10_000, percent_length: 0.3, llm: llm)
          end

          { result: result }
        rescue QuickRacer::ScriptTerminatedError => e
          { error: e.message }
        rescue QuickRacer::OutOfMemoryError => e
          { error: "JavaScript execution exceeded memory limit: #{e.message}" }
        rescue QuickRacer::Error => e
          { error: "JavaScript execution error: #{e.try(:js_message) || e.message}" }
        ensure
          context&.dispose
        end

        def details
          <<~MD


            ```
            #{script}
            ```

          MD
        end

        private

        def description_args
          { script: script }
        end
      end
    end
  end
end
