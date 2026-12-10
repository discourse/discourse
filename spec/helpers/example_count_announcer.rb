# frozen_string_literal: true

# Prints how many examples a run will execute before the first one starts, so
# tools that follow the output can show progress against a total.
class ExampleCountAnnouncer
  TURBO_SUBPROCESS_FORMATTER = "TurboTests::JsonRowsFormatter"

  def self.install(config)
    config.reporter.register_listener(new(config), :start)
  end

  def initialize(config)
    @config = config
  end

  def start(notification)
    # A turbo_rspec subprocess runs only part of the suite. Its stdout goes to
    # the parent's output, where its count would pass for the total.
    return if @config.formatters.any? { |f| f.class.name == TURBO_SUBPROCESS_FORMATTER }

    count = RSpec::Core::Formatters::Helpers.pluralize(notification.count, "example")
    @config.output_stream.puts "Running #{count}"
  end
end
