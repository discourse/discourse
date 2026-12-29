# frozen_string_literal: true

require "shellwords"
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
        :file_order,
        :finished,
        :reported_error,
        keyword_init: true,
      )
    private_constant :WorkerConnection

    def initialize(
      reporter:,
      files:,
      seed:,
      fail_fast:,
      profile:,
      retry_and_log_flaky_tests:,
      ordered:,
      prefork: true
    )
      @reporter = reporter
      @selectors = files.map { |selector| relative_path(selector) }
      @seed = seed
      @ordered = ordered
      @prefork = prefork
      @fail_fast = fail_fast
      @profile = profile
      @retry_and_log_flaky_tests = retry_and_log_flaky_tests && !ordered
      @telemetry = Telemetry.from_env
      @events = Queue.new
      @workers = []
      @regular_queue = []
      @multisite_queue = []
    end

    def run
      files = selected_files
      ids, startup_error = resolve_workers(files)
      prepare_queues(files:, ids:) unless startup_error

      @telemetry&.record_start(seed: @seed, files: files)
      if @retry_and_log_flaky_tests
        Flaky::Manager.remove_flaky_tests
        @reporter.add_formatter(Flaky::FailuresLoggerFormatter.new)
      end
      @reporter.start

      if startup_error
        infrastructure_error(startup_error)
      else
        prefork = @prefork && Prefork.enabled?(ordered: @ordered, worker_count: ids.size)
        if prefork
          begin
            Prefork.boot_environment!
            @reporter.flush_outputs
            Prefork.prepare_for_fork!
          rescue StandardError, ScriptError => error
            infrastructure_error(
              "Could not preboot Rails for RSpec workers: #{error.class}: #{error.message}",
            )
          end
        end

        if !@error
          start_workers(ids, prefork:)
          previous_signals = install_signal_handlers
          handle_events
          stop_workers
          if !@error && !@interrupted && !@stopped_on_failure && unfinished_work?
            infrastructure_error("RSpec workers finished with unclaimed work.")
          end
        end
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
      @reporter.finish do
        @reporter.message("Randomized with seed #{@seed}") unless startup_error
        @reporter
          .failed_examples
          .map(&:command_string)
          .uniq
          .each { |command| @reporter.message("Replay: #{command}") }
      end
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

      failures.zero?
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
      return [] if @selectors.empty?

      configuration = RSpec::Core::Configuration.new
      configuration.files_or_directories_to_run = @selectors
      configuration.files_to_run.map { |file| relative_path(file) }.uniq
    end

    def relative_path(path)
      Pathname.new(File.expand_path(path)).relative_path_from(Pathname.pwd).to_s
    end

    def resolve_workers(files)
      return [], nil if files.empty?

      return ["1"], nil if @ordered

      databases =
        PG.connect(dbname: ENV["RAILS_DB"].presence || "discourse_test") do |connection|
          connection.exec("SELECT datname FROM pg_database WHERE datallowconn").column_values(0)
        end
      count = ParallelTests.determine_number_of_processes(nil)
      raise ArgumentError, "PARALLEL_TEST_PROCESSORS must be positive." unless count.positive?

      @available = (1..count).filter_map { |n| n.to_s if databases.include?("discourse_test_#{n}") }
      if @available.empty?
        return [], "No parallel test databases found. Run RAILS_ENV=test bin/rake parallel:clone."
      end

      [[*@available.shift(files.size), "multisite"], nil]
    end

    def start_workers(ids, prefork:)
      if prefork
        start_preforked_workers(ids)
      else
        ids.each do |worker_id|
          start_worker(worker_id)
          break if @error
        end
      end
    end

    def start_preforked_workers(ids)
      spawned = []
      open_channels = []
      reporter_ios = @reporter.file_outputs

      ids.each do |worker_id|
        channel, child_channel = UNIXSocket.pair
        pid =
          Prefork.fork_worker(
            worker_id:,
            env: worker_env(worker_id),
            channel:,
            child_channel:,
            close_ios: open_channels + reporter_ios,
          )
        open_channels << channel
        spawned << [worker_id, channel, pid]
      rescue SystemCallError => error
        channel&.close
        infrastructure_error("Could not start RSpec worker #{worker_id}: #{error.message}")
        break
      ensure
        child_channel&.close
      end
    ensure
      spawned.each do |worker_id, channel, pid|
        attach_worker(worker_id:, channel:, process: ProcessSession.attach(pid))
      end
    end

    def start_worker(worker_id)
      channel, child_channel = UNIXSocket.pair
      process =
        ProcessSession.new(
          env: worker_env(worker_id),
          command: [RbConfig.ruby, File.join(__dir__, "worker.rb")],
          redirects: {
            3 => child_channel,
          },
        )

      attach_worker(worker_id:, channel:, process:)
    rescue SystemCallError => error
      channel&.close
      infrastructure_error("Could not start RSpec worker #{worker_id}: #{error.message}")
    ensure
      child_channel&.close
    end

    def worker_env(worker_id)
      env = {
        "TEST_ENV_NUMBER" => (worker_id unless @ordered || worker_id == "multisite"),
        "RSPEC_SILENCE_FILTER_ANNOUNCEMENTS" => "1",
      }
      env["DISCOURSE_RSPEC_PROFILE_EACH_EXAMPLE"] = "1" if @profile
      env.merge!(@telemetry.env(worker_id)) if @telemetry
      env
    end

    def attach_worker(worker_id:, channel:, process:)
      worker =
        WorkerConnection.new(id: worker_id, file_order: [], channel: channel, process: process)
      @workers << worker
      @telemetry&.process_spawned(worker_id)
      worker.reader = Thread.new { read_events(worker) }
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
            telemetry_path: @telemetry&.examples_path(worker.id),
            ordered: @ordered,
          )
        when "pending_migrations"
          if @ordered || worker.id == "multisite"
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
          unless worker.process.stop
            infrastructure_error("RSpec worker #{worker.id} left running child processes.")
          end
          infrastructure_error("RSpec worker #{worker.id} #{status}.") unless status.success?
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
      @regular_queue = @ordered ? files.dup : files.shuffle(random: Random.new(@seed.to_i))

      # Ruby can declare examples only when TEST_ENV_NUMBER is unset.
      @multisite_queue = ids.include?("multisite") ? files.dup : []
    end

    def dispatch(worker)
      queue = worker.id == "multisite" ? @multisite_queue : @regular_queue
      files = queue.shift(worker.id == "multisite" ? queue.size : 1)
      worker.files = files.presence
      files.each do |file|
        worker.file_order << file
        @telemetry&.record_claim(worker.id, file:)
      end
      send_command(worker, files:)
    end

    def send_command(worker, **command)
      worker.channel.puts(JSON.generate(command))
    rescue Errno::EPIPE, Errno::ECONNRESET => error
      infrastructure_error("Cannot dispatch to RSpec worker #{worker.id}: #{error.message}")
    end

    def record_example(worker, event:)
      status = event.fetch(:type)
      command = replay_command(worker) if status == "example_failed"
      example =
        FakeExample.from_obj(event.fetch(:example), process_id: worker.id, command_string: command)
      @reporter.public_send(status, example)
      if status == "example_failed" && @fail_fast && @reporter.failed_examples.size >= @fail_fast &&
           unfinished_work?
        @stopped_on_failure = true
        @reporter.message("Stopping turbo RSpec after #{@reporter.failed_examples.size} failures.")
      end
    end

    def replay_command(worker)
      command =
        if worker.id == "multisite"
          %w[bin/rspec --tag type:multisite]
        else
          %w[bin/turbo_rspec --ordered]
        end
      command.push("--seed", @seed)
      command << "--" if worker.file_order.any? { |path| path.start_with?("-") }
      Shellwords.join(command + worker.file_order)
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
