# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class RandomPicker < Tool
        def self.signature
          {
            name: name,
            description:
              "Handles a variety of random decisions based on the format of each input element",
            parameters: [
              {
                name: "options",
                description:
                  "Add one choice per item to pick one at random. Use a range (e.g. 1-6) or a comma-separated group (e.g. Sam, Jane, Joe) to pick within that item.",
                type: "array",
                item_type: "string",
                required: true,
              },
            ],
          }
        end

        def self.name
          "random_picker"
        end

        def invoke
          result = nil
          # can be a naive list of strings
          if choices.none? { |choice| choice.match?(/\A\d+-\d+\z/) || choice.include?(",") }
            result = choices.sample
          else
            result =
              choices.map do |option|
                case option
                when /\A\d+-\d+\z/ # Range format, e.g., "1-6"
                  random_range(option)
                when /,/ # Comma-separated values, e.g., "sam,jane,joe"
                  pick_list(option)
                else
                  "Invalid format: #{option}"
                end
              end
          end

          @last_result = result
          { options: choices, result: result }
        end

        private

        def choices
          parameters[:options]
        end

        def random_range(range_str)
          low, high = range_str.split("-").map(&:to_i)
          rand(low..high)
        end

        def pick_list(list_str)
          list_str.split(",").map(&:strip).sample
        end

        def description_args
          { options: choices, result: @last_result }
        end
      end
    end
  end
end
