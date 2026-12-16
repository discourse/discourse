# frozen_string_literal: true

module TurboTests
  # An RSpec formatter used for each subprocess during parallel test execution
  class JsonRowsFormatter
    RSpec::Core::Formatters.register(
      self,
      :dump_summary,
      :example_failed,
      :example_passed,
      :example_pending,
      :message,
    )

    attr_reader :output

    def initialize(output, &on_example)
      @output = output
      @on_example = on_example
    end

    def example_passed(notification)
      example_result(:example_passed, notification.example)
    end

    def example_pending(notification)
      example_result(:example_pending, notification.example)
    end

    def example_failed(notification)
      example_result(:example_failed, notification.example)
    end

    def dump_summary(notification)
      count = notification.errors_outside_of_examples_count
      output_row(type: :non_example_errors, count:) if count.positive?
    end

    def message(notification)
      output_row(type: :message, message: notification.message)
    end

    private

    def example_result(type, example)
      return if @on_example && !@on_example.call(example)

      output_row(
        type: type,
        example: JsonExample.new(example).to_json,
        replay_service: example.metadata[:turbo_rspec_service],
      )
    end

    def output_row(obj)
      output.puts(obj.to_json)
      output.flush
    end
  end
end
