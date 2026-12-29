# frozen_string_literal: true

# Opt-in per-example measurements for comparing test infrastructure changes.
# Recording is enabled only while `--format TestTelemetry::Formatter` is
# active; `bin/turbo_rspec` adds it to every process when
# DISCOURSE_TEST_TELEMETRY=1, and prints the results to the job log.
#
# Timings nest rather than partition. For example, `teardown_reset` contains
# `driver_reset`, which contains `reuse_*` and `new_page_*`. Never sum a timing
# with the timings it contains.
#
# Only call the recorders from the thread running the example.
module TestTelemetry
  PROCESS_ENV = "DISCOURSE_TEST_TELEMETRY_PROCESS"

  def self.enabled?
    !@output.nil?
  end

  def self.now
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  # Records count, total, first and max wall time under `name`.
  def self.time(name)
    return yield unless enabled?

    stack.push(name)
    start = now
    begin
      yield
    ensure
      stack.pop
      duration = now - start
      timing = (current[:timings][name] ||= { n: 0, s: 0.0, first: duration, max: 0.0 })
      timing[:n] += 1
      timing[:s] += duration
      timing[:max] = duration if duration > timing[:max]
    end
  end

  def self.within?(name)
    enabled? && stack.include?(name)
  end

  def self.count(name, by = 1)
    return unless enabled?
    current[:counts][name] = current[:counts].fetch(name, 0) + by
  end

  def self.value(name, value)
    current[:values][name] = value if enabled?
  end

  def self.event(name, **attributes)
    current[:events] << { name:, at: now, **attributes } if enabled?
  end

  # Reported as `teardown_s`, from this call until the example finishes.
  def self.mark_teardown
    @teardown_started_at = now if enabled?
  end

  # Rows that describe the process rather than an example.
  def self.emit(row)
    return unless enabled?
    @output.puts(row.to_json)
    @output.flush
  end

  def self.emit_once(row)
    return unless enabled?
    emitted = (@emitted ||= Set.new)
    emit(row) if emitted.add?(row)
  end

  def self.start_example
    @current = nil
    @teardown_started_at = nil
    @example_started_at = now
  end

  def self.finish_example
    finished_at = now
    data = current
    @current = nil
    data[:timings].each_value { |timing| timing.transform_values! { _1.round(6) } }
    data[:events].each { |event| event[:duration_s] = event[:duration_s]&.round(6) }

    {
      started_at: @example_started_at,
      wall_s: (finished_at - @example_started_at).round(6),
      teardown_s: @teardown_started_at && (finished_at - @teardown_started_at).round(6),
      **data,
    }
  end

  def self.current
    @current ||= { timings: {}, counts: {}, values: {}, events: [] }
  end
  private_class_method :current

  def self.stack
    @stack ||= []
  end
  private_class_method :stack

  def self.output=(output)
    @output = output
  end

  class Formatter
    RSpec::Core::Formatters.register(self, :start, :example_started, :example_finished, :close)

    def initialize(output, example_filter: nil)
      @example_filter = example_filter
      TestTelemetry.output = output
    end

    def start(notification)
      TestTelemetry.emit(
        type: "process",
        process: ENV[TestTelemetry::PROCESS_ENV],
        pid: Process.pid,
        started_at: TestTelemetry.now,
        load_time_s: notification.load_time,
        examples: notification.count,
      )
    end

    def example_started(notification)
      return if @example_filter && !@example_filter.call(notification.example)

      TestTelemetry.start_example
    end

    def example_finished(notification)
      example = notification.example
      return if @example_filter && !@example_filter.call(example)

      result = example.execution_result

      TestTelemetry.emit(
        type: "example",
        id: example.id,
        location: example.location,
        status: result.status,
        exception: result.exception&.class&.name,
        run_time_s: result.run_time&.round(6),
        **TestTelemetry.finish_example,
      )
    end

    def close(_notification)
      TestTelemetry.emit(type: "close", at: TestTelemetry.now)
      TestTelemetry.output = nil
    end
  end
end
