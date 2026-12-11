# frozen_string_literal: true

module TurboTests
  # An RSpec formatter used for each subprocess during parallel test execution
  class JsonRowsFormatter
    RSpec::Core::Formatters.register(self, :dump_summary, :message)

    attr_reader :output

    def initialize(output)
      @output = output
    end

    def dump_summary(notification)
      count = notification.errors_outside_of_examples_count
      output_row(type: :non_example_errors, count:) if count.positive?
    end

    def message(notification)
      output_row(type: :message, message: notification.message)
    end

    private

    def output_row(obj)
      output.puts(obj.to_json)
      output.flush
    end
  end
end
