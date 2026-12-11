# frozen_string_literal: true

# Prints how many examples a run will execute before the first one starts, so
# tools that follow the output can show progress against a total.
class ExampleCountAnnouncer
  # Any other formatter may write machine-readable output to the same stream,
  # such as JSON lines or a turbo_rspec subprocess's partial results. RSpec
  # adds the deprecation formatter to every run.
  HUMAN_READABLE_FORMATTERS = [
    RSpec::Core::Formatters::ProgressFormatter,
    RSpec::Core::Formatters::DocumentationFormatter,
    RSpec::Core::Formatters::DeprecationFormatter,
  ]

  def self.install(config)
    config.reporter.register_listener(new(config), :start)
  end

  def initialize(config)
    @config = config
  end

  def start(notification)
    return if @config.formatters.any? { |f| HUMAN_READABLE_FORMATTERS.exclude?(f.class) }

    count = RSpec::Core::Formatters::Helpers.pluralize(notification.count, "example")
    @config.output_stream.puts "Running #{count}"
  end
end
