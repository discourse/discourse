# frozen_string_literal: true

require "socket"
require "shellwords"

require_relative "example_queue"

module TurboTests
  class Runner
    WorkerConnection =
      Struct.new(
        :id,
        :channel,
        :process,
        :reader,
        :file,
        :assignment,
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
      @fail_fast = fail_fast
      @profile = profile
      @retry_and_log_flaky_tests = retry_and_log_flaky_tests && replay.nil?
      @replay = replay
      @replay_log = ReplayLog.new(seed: @seed, selectors: @selectors) unless @replay
      @telemetry = Telemetry.from_env
      @events = Queue.new
      @workers = []
      @waiting = []
      @failure_count = 0
    end

    def run
      check_for_migrations
      files = selected_files
      if @replay
        @replay_steps = @replay.fetch(:steps).dup
      else
        discovery_order = files.shuffle(random: Random.new(@seed.to_i))
        @regular_queue = ExampleQueue.new(discovery_order)
        @multisite_queue = ExampleQueue.new(discovery_order)
      end

      previous_signals = install_signal_handlers
      @telemetry&.record_start(seed: @seed, files: files)
      if @retry_and_log_flaky_tests
        Flaky::Manager.remove_flaky_tests
        @reporter.add_formatter(Flaky::FailuresLoggerFormatter.new)
      end
      @reporter.start

      worker_ids(files).each { |worker_id| start_worker(worker_id) }
      handle_events
      stop_workers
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
      @replay_log&.write
      @reporter.finish
      @telemetry&.record_first_pass(
        failed_examples: @reporter.failed_examples,
        error: @error || @non_example_errors,
      )

      if @error || @interrupted || @non_example_errors
        Flaky::Manager.remove_flaky_tests if @retry_and_log_flaky_tests
        return false
      end

      if @retry_and_log_flaky_tests && @failure_count.positive?
        if @failure_count <= 10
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

      @failure_count.zero?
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
      return @replay.fetch(:steps).map { |step| step.fetch(:file) }.uniq if @replay
      return [] if @selectors.empty?

      configuration = RSpec::Core::Configuration.new
      configuration.files_or_directories_to_run = @selectors
      configuration.files_to_run.map { |file| relative_path(file) }.uniq
    end

    def relative_path(path)
      Pathname.new(File.expand_path(path)).relative_path_from(Pathname.pwd).to_s
    end

    def check_for_migrations
      ActiveRecord::Migrator.migrations_paths = ActiveRecord::Tasks::DatabaseTasks.migrations_paths
      ActiveRecord::Migration.check_all_pending!
    rescue ActiveRecord::PendingMigrationError
      warn "There are pending migrations, run rake parallel:migrate"
      exit 1
    end

    def worker_ids(files)
      return replay_worker_ids if @replay
      return [] if files.empty?

      count = ParallelTests.determine_number_of_processes(nil)
      raise ArgumentError, "PARALLEL_TEST_PROCESSORS must be positive." unless count.positive?

      statuses = test_database_statuses((1..count).map(&:to_s))
      ids = statuses.select { |_, status| status == :current }.keys
      if ids.empty?
        message =
          if statuses.value?(:stale)
            "No parallel test databases have a current schema. Run RAILS_ENV=test bin/rake parallel:migrate."
          else
            "No parallel test databases found. Run RAILS_ENV=test bin/rake parallel:clone."
          end
        infrastructure_error(message)
        return []
      end

      ["multisite", *ids]
    end

    def replay_worker_ids
      id = @replay.fetch(:worker_id)
      return [id] if id == "multisite"

      database = "discourse_test_#{id}"
      status = test_database_statuses([id]).fetch(id)
      return [id] if status == :current

      message =
        if status == :stale
          "Replay requires a current schema on #{database}. Run RAILS_ENV=test bin/rake parallel:migrate."
        else
          "Replay requires #{database}. Run createdb --maintenance-db=postgres --template=discourse_test #{database}."
        end
      infrastructure_error(message)
      []
    end

    def test_database_statuses(worker_ids)
      ActiveRecord::Base.with_connection do |connection|
        databases =
          connection.select_values("SELECT datname FROM pg_database WHERE datallowconn").to_set
        migrations = connection.pool.migration_context
        required_versions = migrations.migrations.map { |migration| migration.version.to_s }
        query =
          "SELECT version FROM #{connection.quote_table_name(migrations.schema_migration.table_name)}"
        connection_parameters = connection.raw_connection.conninfo_hash.compact

        worker_ids.to_h do |id|
          database = "discourse_test_#{id}"
          status =
            if !databases.include?(database)
              :missing
            elsif test_database_current?(
                  connection_parameters: connection_parameters.merge(dbname: database),
                  query:,
                  required_versions:,
                )
              :current
            else
              :stale
            end
          [id, status]
        end
      end
    end

    def test_database_current?(connection_parameters:, query:, required_versions:)
      PG.connect(**connection_parameters) do |connection|
        connection.exec(query) { |result| (required_versions - result.column_values(0)).empty? }
      end
    rescue PG::Error
      false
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
        case event.fetch(:type)
        when "boot"
          send_command(
            worker,
            seed: @seed,
            selectors: @selectors,
            multisite: worker.id == "multisite",
            telemetry_path: @telemetry&.examples_path(worker.id),
            replay_target: @replay&.fetch(:target),
          )
        when "ready"
          if worker.assignment || @waiting.include?(worker)
            infrastructure_error("Unexpected work request from RSpec worker #{worker.id}.")
          else
            @telemetry&.record_ready(worker.id, at: event[:at])
            @waiting << worker
            dispatch_waiting(newly_ready: worker)
          end
        when "discovered"
          record_discovery(worker, event: event)
        when "example_passed", "example_pending", "example_failed"
          record_example(worker, event: event)
        when "message"
          @reporter.message(event.fetch(:message))
        when "non_example_errors"
          @non_example_errors = true
          worker.reported_error = true
          event.fetch(:count).times { @reporter.error_outside_of_examples }
        when "worker_finished"
          @fail_if_no_examples ||= event.fetch(:fail_if_no_examples)
          @empty_filter_fallback ||= event.fetch(:empty_filter_fallback)
          worker.finished = event.fetch(:success)
          unless worker.finished && !worker.assignment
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
          end
        when "signal"
          @interrupted = true
          @reporter.message("Stopping turbo RSpec after SIG#{event.fetch(:signal)}.")
        when "protocol_error"
          infrastructure_error("Cannot read RSpec worker #{worker.id}: #{event.fetch(:message)}")
        else
          infrastructure_error(
            "Unexpected event from RSpec worker #{worker.id}: #{event.fetch(:type)}",
          )
        end
        STDOUT.flush
      end
    end

    def queue_for(worker)
      worker.id == "multisite" ? @multisite_queue : @regular_queue
    end

    def dispatch_waiting(newly_ready: nil)
      @waiting.delete_if do |worker|
        break if @error

        command =
          if @replay
            @replay_steps.shift
          else
            queue_for(worker).next_assignment(worker_id: worker.id, preferred_file: worker.file)
          end
        next false if command == :wait

        worker.assignment = command
        if command
          worker.file = command.fetch(:file)
          @replay_log&.record(worker_id: worker.id, assignment: command)
          puts "[#{worker.id}] #{command[:example_id] || worker.file}" if @verbose
        end
        send_command(worker, **(command || { type: "finish" }))
        @telemetry&.record_dispatch(
          worker.id,
          assignment: command,
          immediate: worker == newly_ready,
        )
        true
      end
    end

    def record_discovery(worker, event:)
      assignment = worker.assignment
      file = event.fetch(:file)
      assignments = event.fetch(:assignments)
      ids = assignments.map(&:first)
      unless assignment == { type: "discover", file: } && ids.uniq.size == ids.size
        infrastructure_error("Unexpected discovery of #{file} from RSpec worker #{worker.id}.")
        return
      end

      worker.assignment = nil
      unless @replay
        queue_for(worker).discovered(file: file, assignments: assignments, worker_id: worker.id)
      end
      dispatch_waiting
    end

    def send_command(worker, **command)
      worker.channel.puts(JSON.generate(command))
    rescue Errno::EPIPE, Errno::ECONNRESET => error
      infrastructure_error("Cannot dispatch to RSpec worker #{worker.id}: #{error.message}")
    end

    def record_example(worker, event:)
      payload = event.fetch(:example)
      example_id = payload.fetch("id")
      unless worker.assignment&.fetch(:example_id, nil) == example_id
        infrastructure_error("Unexpected result for #{example_id} from RSpec worker #{worker.id}.")
        return
      end

      worker.assignment = nil
      if service = event[:replay_service]
        @replay_log&.record_service_environment(worker_id: worker.id, service:)
      end
      if event.fetch(:type) == "example_failed" && @replay_log
        if command = @replay_log.failure_command(worker_id: worker.id, example_id: example_id)
          @reporter.message("Replay: #{command}")
        else
          command = Shellwords.join(["bin/rspec", "--seed", @seed, "--", example_id])
          @reporter.message("Rerun: #{command}")
        end
      end
      example = FakeExample.from_obj(payload, process_id: worker.id, command_string: command)

      @reporter.public_send(event.fetch(:type), example)
      if event.fetch(:type) == "example_failed"
        @failure_count += 1
        if @fail_fast && @failure_count >= @fail_fast && unfinished_work?
          @stopped_on_failure = true
          @reporter.message("Stopping turbo RSpec after #{@failure_count} failures.")
        end
      end
    end

    def unfinished_work?
      queues = [@regular_queue, @multisite_queue]
      @workers.any?(&:assignment) ||
        queues.any? { |queue| queue.files.any? || queue.pending_examples.positive? }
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
          assignment = worker.assignment
          "[#{worker.id}] #{assignment[:example_id] || assignment[:file]}" if assignment
        end
      if @replay
        waiting = @replay_steps.count { |step| step[:type] == "example" }
        discovery = @replay_steps.size - waiting
        examples = @replay_steps.filter_map { |step| step[:example_id] }.first(5)
      else
        queues = [@regular_queue, @multisite_queue]
        waiting = queues.sum(&:pending_examples)
        discovery = queues.sum { |queue| queue.files.size }
        examples = queues.flat_map { |queue| queue.first_pending_examples(5) }.first(5)
      end
      return if active.empty? && waiting.zero? && discovery.zero?

      @reporter.message(
        "Incomplete work: #{waiting} examples waiting, #{active.size} claims in flight, #{discovery} files awaiting discovery.",
      )
      active.each { |claim| @reporter.message(claim) }
      examples.each { |example_id| @reporter.message("[waiting] #{example_id}") }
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
