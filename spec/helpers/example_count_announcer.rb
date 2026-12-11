# frozen_string_literal: true

# Prints how many examples a run will execute before the first one starts, so
# tools that follow the output can show progress against a total.
class ExampleCountAnnouncer
  RESULT_FORMATTERS = [
    RSpec::Core::Formatters::ProgressFormatter,
    RSpec::Core::Formatters::DocumentationFormatter,
  ]

  # Any other formatter may write machine-readable output to the same stream,
  # such as JSON lines or a turbo_rspec subprocess's partial results. RSpec
  # adds the rest of these to runs on its own.
  HUMAN_READABLE_FORMATTERS = [
    *RESULT_FORMATTERS,
    RSpec::Core::Formatters::DeprecationFormatter,
    RSpec::Core::Formatters::FallbackMessageFormatter,
    RSpec::Core::Formatters::ProfileFormatter,
  ]

  def self.install(config)
    config.reporter.register_listener(new(config), :start)
  end

  def initialize(config)
    @config = config
  end

  def start(notification)
    formatters = @config.formatters
    return if formatters.any? { |f| HUMAN_READABLE_FORMATTERS.exclude?(f.class) }

    count = RSpec::Core::Formatters::Helpers.pluralize(notification.count, "example")
    outputs = formatters.filter_map { |f| f.output if RESULT_FORMATTERS.include?(f.class) }
    outputs.uniq.each { |output| output.puts "Running #{count}" }
  end
end
