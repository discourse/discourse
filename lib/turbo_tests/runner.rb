# frozen_string_literal: true

require "socket"

module TurboTests
  class Runner
    WorkerConnection =
      Struct.new(
        :id,
        :channel,
        :process,
        :reader,
        :files,
        :finished,
        :reported_error,
        keyword_init: true,
      )
    private_constant :WorkerConnection

    def initialize(
      reporter:,
      files:,
      seed:,
      verbose:,
      fail_fast:,
      profile:,
      retry_and_log_flaky_tests:,
      replay:
    )
      @reporter = reporter
      @selectors =
        replay ? replay.fetch(:selectors) : files.map { |selector| relative_path(selector) }
      @seed = replay ? replay.fetch(:seed) : seed
      @verbose = verbose
      @fail_fast = fail_fast unless replay
      @profile = profile
      @retry_and_log_flaky_tests = retry_and_log_flaky_tests && replay.nil?
      @replay = replay
      @replay_log = ReplayLog.new(seed: @seed, selectors: @selectors) unless @replay
      @telemetry = Telemetry.from_env
      @events = Queue.new
      @workers = []
    end

    def run
      files = selected_files
      ids = worker_ids(files)
      prepare_queues(files:, ids:)

      previous_signals = install_signal_handlers
      @telemetry&.record_start(seed: @seed, files: files)
      if @retry_and_log_flaky_tests
        Flaky::Manager.remove_flaky_tests
        @reporter.add_formatter(Flaky::FailuresLoggerFormatter.new)
      end
      @reporter.start

      ids.each { |worker_id| start_worker(worker_id) }
      handle_events
      stop_workers
      if !@error && !@interrupted && !@stopped_on_failure && unfinished_work?
        infrastructure_error("RSpec workers finished with unclaimed work.")
      end
      incomplete_run = report_incomplete
      unless @reporter.examples_ran? || @error || @interrupted || @non_example_errors
        if @empty_filter_fallback
          infrastructure_error(
            "All examples were filtered out. Use bin/rspec to run with run_all_when_everything_filtered.",
          )
        elsif @fail_if_no_examples
          infrastructure_error(
            "No examples ran and RSpec is configured to fail on an empty selection.",
          )
        end
      end
      if @replay && !(@error || @interrupted || @non_example_errors)
        target = @replay.fetch(:target)
        if @replay_status == "example_passed"
          @reporter.message("Replay target #{target} passed.")
        elsif !@replay_status
          infrastructure_error("Replay target #{target} did not run.")
        end
      end
      @reporter.finish { @replay_log&.report(@reporter, verbose: @verbose) }
      @telemetry&.record_first_pass(
        failed_examples: @reporter.failed_examples,
        error: @error || @non_example_errors,
      )

      if @error || @interrupted || @non_example_errors
        Flaky::Manager.remove_flaky_tests if @retry_and_log_flaky_tests
        return false
      end

      failures = @reporter.failed_examples.size
      if @retry_and_log_flaky_tests && failures.positive?
        if failures <= 10
          puts "Retrying failed examples and logging flaky tests..."
          locations = Flaky::Manager.potential_flaky_tests
          retry_passed =
            if @telemetry
              @telemetry.record_retry(locations) { retry_examples(locations) }
            else
              retry_examples(locations)
            end
          return retry_passed && !incomplete_run
        end

        puts "Retry and log flaky tests was enabled but ignored because there are more than 10 failures."
        Flaky::Manager.remove_flaky_tests
      end

      @replay ? @replay_status == "example_passed" : failures.zero?
    ensure
      stop_workers unless @workers.empty?
      previous_signals.each { |signal, handler| Signal.trap(signal, handler) } if previous_signals
      @telemetry&.finish
    end

    private

    def install_signal_handlers
      %w[INT TERM].to_h do |signal|
        [signal, Signal.trap(signal) { @events << [nil, { type: "signal", signal: signal }] }]
      end
    end

    def selected_files
      return @replay.fetch(:files) if @replay
      return [] if @selectors.empty?

      configuration = RSpec::Core::Configuration.new
      configuration.files_or_directories_to_run = @selectors
      configuration.files_to_run.map { |file| relative_path(file) }.uniq
    end

    def relative_path(path)
      Pathname.new(File.expand_path(path)).relative_path_from(Pathname.pwd).to_s
    end

    def worker_ids(files)
      return [] if files.empty?

      id = @replay&.fetch(:worker_id)
      return [id] if id == "multisite"

      databases =
        PG.connect(dbname: ENV["RAILS_DB"].presence || "discourse_test") do |connection|
          connection.exec("SELECT datname FROM pg_database WHERE datallowconn").column_values(0)
        end
      if id
        return [id] if databases.include?("discourse_test_#{id}")

        infrastructure_error(
          "Replay requires discourse_test_#{id}. Run createdb --maintenance-db=postgres --template=discourse_test discourse_test_#{id}.",
        )
        return []
      end

      count = ParallelTests.determine_number_of_processes(nil)
      raise ArgumentError, "PARALLEL_TEST_PROCESSORS must be positive." unless count.positive?

      @available = (1..count).filter_map { |n| n.to_s if databases.include?("discourse_test_#{n}") }
      if @available.empty?
        infrastructure_error(
          "No parallel test databases found. Run RAILS_ENV=test bin/rake parallel:clone.",
        )
        return []
      end

      [*@available.shift(files.size), "multisite"]
    end

    def start_worker(worker_id)
      channel, child_channel = UNIXSocket.pair
      env = {
        "TEST_ENV_NUMBER" => (worker_id unless worker_id == "multisite"),
        "RSPEC_SILENCE_FILTER_ANNOUNCEMENTS" => "1",
      }
      env["DISCOURSE_RSPEC_PROFILE_EACH_EXAMPLE"] = "1" if @profile
      env.merge!(@telemetry.env(worker_id)) if @telemetry
      process =
        ProcessSession.new(
          env: env,
          command: [RbConfig.ruby, File.join(__dir__, "worker.rb")],
          redirects: {
            3 => child_channel,
          },
        )

      worker = WorkerConnection.new(id: worker_id, channel: channel, process: process)
      @workers << worker
      @telemetry&.process_spawned(worker_id)
      worker.reader = Thread.new { read_events(worker) }
    rescue SystemCallError => error
      channel&.close
      infrastructure_error("Could not start RSpec worker #{worker_id}: #{error.message}")
    ensure
      child_channel&.close
    end

    def read_events(worker)
      buffer = +""
      loop do
        worker_running = worker.process.running?
        case chunk = worker.channel.read_nonblock(16_384, exception: false)
        when String
          buffer << chunk
          while (newline = buffer.index("\n"))
            @events << [worker, JSON.parse(buffer.slice!(0..newline)).symbolize_keys]
          end
        when :wait_readable
          break unless worker_running

          IO.select([worker.channel], nil, nil, 0.1)
        when nil
          break
        end
      end
      @events << [worker, { type: "disconnected" }]
      @events << [worker, { type: "exited", status: worker.process.status }]
    rescue IOError, SystemCallError, JSON::ParserError => error
      @events << [worker, { type: "protocol_error", message: error.message }]
    end

    def handle_events
      remaining = @workers.size
      while remaining.positive? && !@error && !@interrupted && !@stopped_on_failure
        worker, event = @events.pop
        flushed = false
        case event.fetch(:type)
        when "boot"
          send_command(
            worker,
            seed: @seed,
            selectors: @selectors,
            multisite: worker.id == "multisite",
            report_example_counts: worker.id == "multisite" && @regular_worker_count > 1,
            telemetry_path: @telemetry&.examples_path(worker.id),
            replay_order: @replay&.fetch(:order),
            replay_setup: @replay&.dig(:setup),
          )
        when "setup"
          plugins = event.fetch(:plugins).map { |path| relative_path(path) }
          if @replay
            different = plugins.to_set ^ @replay.fetch(:plugins).to_set
            if different.any?
              infrastructure_error(
                "Replay requires the original plugin set. Check #{different.to_a.join(", ")}.",
              )
            end
          else
            @replay_log.record_setup(worker_id: worker.id, digest: event.fetch(:digest), plugins:)
          end
        when "pending_migrations"
          if @replay || worker.id == "multisite"
            infrastructure_error(
              "There are pending migrations. Run RAILS_ENV=test bin/rake parallel:migrate.",
            )
          else
            warn "Skipping discourse_test_#{worker.id} with pending migrations. Run RAILS_ENV=test bin/rake parallel:migrate."
            if replacement = @available.shift
              start_worker(replacement)
              remaining += 1
            end
          end
        when "example_counts"
          prioritize_remaining_files(event.fetch(:counts))
        when "ready"
          dispatch(worker)
        when "example_passed", "example_pending", "example_failed"
          record_example(worker, event: event)
          flushed = true
        when "message"
          @reporter.message(event.fetch(:message))
          flushed = true
        when "non_example_errors"
          @non_example_errors = true
          worker.reported_error = true
          event.fetch(:count).times { @reporter.error_outside_of_examples }
          flushed = true
        when "worker_finished"
          @fail_if_no_examples ||= event.fetch(:fail_if_no_examples)
          @empty_filter_fallback ||= event.fetch(:empty_filter_fallback)
          worker.finished = event.fetch(:success)
          unless worker.finished && !worker.files
            infrastructure_error(
              "RSpec worker #{worker.id} could not complete its work.",
              already_counted: !worker.finished && worker.reported_error,
            )
          end
        when "disconnected"
          unless worker.finished
            infrastructure_error(
              "RSpec worker #{worker.id} disconnected before completing its work.",
            )
          end
        when "exited"
          remaining -= 1
          status = event.fetch(:status)
          @telemetry&.process_exited(worker.id, status.exitstatus)
          @telemetry&.process_finished(worker.id)
          infrastructure_error("RSpec worker #{worker.id} #{status}.") unless status.success?
          if @reporter.formatters.any? { |formatter| formatter.is_a?(DocumentationFormatter) }
            @reporter.message("[#{worker.id}] DONE (#{@workers.size - remaining}/#{@workers.size})")
            flushed = true
          end
        when "signal"
          @interrupted = true
          @reporter.message("Stopping turbo RSpec after SIG#{event.fetch(:signal)}.")
          flushed = true
        when "protocol_error"
          infrastructure_error("Cannot read RSpec worker #{worker.id}: #{event.fetch(:message)}")
        else
          infrastructure_error(
            "Unexpected event from RSpec worker #{worker.id}: #{event.fetch(:type)}",
          )
        end
        STDOUT.flush if flushed || @error
      end
    end

    def prepare_queues(files:, ids:)
      @regular_worker_count = ids.count { |id| id != "multisite" }
      @files_after_first_round = files.size - @regular_worker_count
      @regular_queue = @replay ? files.dup : files.shuffle(random: Random.new(@seed.to_i))
      @regular_queue.clear if @replay&.fetch(:worker_id) == "multisite"

      # Ruby can declare examples only when TEST_ENV_NUMBER is unset.
      @multisite_queue = ids.include?("multisite") ? files.dup : []
    end

    def prioritize_remaining_files(counts)
      return if counts.empty?

      # Preserve the seeded first round even if multisite finishes loading first.
      waiting = @regular_queue.pop(@files_after_first_round)
      share = counts.values.sum / @regular_worker_count
      large, rest = waiting.partition { |file| counts.fetch(file, 0) > share }

      # Start files larger than a worker's share next. Leave short files for the end.
      tail = rest.pop(rest.size / 2)
      tail.sort_by! { |file| [-counts.fetch(file, 0), -File.size?(file).to_i] }
      @regular_queue.concat(large, rest, tail)
    end

    def dispatch(worker)
      queue = worker.id == "multisite" ? @multisite_queue : @regular_queue
      files = queue.shift(worker.id == "multisite" ? queue.size : 1)
      worker.files = files.presence
      files.each do |file|
        @replay_log&.claim(worker_id: worker.id, file:)
        @telemetry&.record_claim(worker.id, file:)
        puts "[#{worker.id}] #{file}" if @verbose
      end
      send_command(worker, files:)
    end

    def send_command(worker, **command)
      worker.channel.puts(JSON.generate(command))
    rescue Errno::EPIPE, Errno::ECONNRESET => error
      infrastructure_error("Cannot dispatch to RSpec worker #{worker.id}: #{error.message}")
    end

    def record_example(worker, event:)
      payload = event.fetch(:example)
      example_id = payload.fetch("id")
      example = FakeExample.from_obj(payload, process_id: worker.id, command_string: nil)
      @replay_log&.example(
        worker_id: worker.id,
        example_id:,
        service: event[:replay_service],
        failure: (example if event.fetch(:type) == "example_failed"),
      )

      status = event.fetch(:type)
      @replay_status = status if @replay&.fetch(:target) == example_id
      @reporter.public_send(status, example)
      if status == "example_failed" && @fail_fast && @reporter.failed_examples.size >= @fail_fast &&
           unfinished_work?
        @stopped_on_failure = true
        @reporter.message("Stopping turbo RSpec after #{@reporter.failed_examples.size} failures.")
      end
    end

    def unfinished_work?
      @workers.any?(&:files) || @regular_queue.any? || @multisite_queue.any?
    end

    def infrastructure_error(message, already_counted: false)
      @reporter.message(message)
      @reporter.error_outside_of_examples unless already_counted
      @error = true
    end

    def report_incomplete
      return unless @error || @interrupted || @stopped_on_failure

      active =
        @workers.filter_map do |worker|
          worker.files && "[#{worker.id}] #{worker.files.first(5).join(", ")}"
        end
      waiting = @regular_queue.size + @multisite_queue.size
      return if active.empty? && waiting.zero?

      @reporter.message("Incomplete work: #{waiting} waiting, #{active.size} in flight.")
      active.each { |file| @reporter.message(file) }
      @regular_queue.first(5).each { |file| @reporter.message("[waiting] #{file}") }
      @multisite_queue.first(5).each { |file| @reporter.message("[waiting: multisite] #{file}") }
      true
    end

    def stop_workers
      return if @workers.empty? || @workers_stopped

      @workers_stopped = true
      unless ProcessSession.stop_all(@workers.map(&:process))
        infrastructure_error("Some RSpec worker processes did not exit.")
      end
      @workers.each do |worker|
        worker.channel.close
        worker.reader&.join(1)
      end
    end

    def retry_examples(locations)
      command = [
        "bundle",
        "exec",
        "rspec",
        "--format",
        "documentation",
        "--format",
        "TurboTests::Flaky::FlakyDetectorFormatter",
        *(@telemetry ? @telemetry.rspec_args("retry") : []),
        *locations,
      ]
      env = { "RSPEC_FAIL_FAST" => nil }
      env.merge!(@telemetry.env("retry")) if @telemetry
      process = ProcessSession.new(command:, env:)
      observer = Thread.new { @events << [nil, { type: "retry_exited", status: process.status }] }

      loop do
        _, event = @events.pop
        case event.fetch(:type)
        when "retry_exited"
          status = event.fetch(:status)
          Flaky::Manager.remove_flaky_tests if status.signaled?
          return status.success?
        when "signal"
          warn "Stopping RSpec retry after SIG#{event.fetch(:signal)}."
          Flaky::Manager.remove_flaky_tests
          return false
        end
      end
    ensure
      ProcessSession.stop_all([process]) if process
      observer&.join(1)
    end
  end
end
