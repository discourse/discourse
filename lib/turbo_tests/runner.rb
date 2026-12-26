# frozen_string_literal: true

require "shellwords"
require "socket"
require "tmpdir"

module TurboTests
  class Runner
    WorkerConnection =
      Struct.new(
        :id,
        :channel,
        :process,
        :reader,
        :files,
        :file_run,
        :file_entries,
        :finished,
        :reported_error,
        keyword_init: true,
      )
    private_constant :WorkerConnection

    FileRun =
      Struct.new(
        :id,
        :file,
        :claim_prefix,
        :claimed_at,
        :first_result_at,
        :setup_seconds,
        :example_ids,
        :example_digest,
        :expected_ids,
        :reported_ids,
        :total_example_seconds,
        :active_workers,
        :workers,
        keyword_init: true,
      )
    private_constant :FileRun

    def initialize(
      reporter:,
      files:,
      seed:,
      fail_fast:,
      profile:,
      retry_and_log_flaky_tests:,
      ordered:
    )
      @reporter = reporter
      @selectors = files.map { |selector| relative_path(selector) }
      @seed = seed
      @ordered = ordered
      @fail_fast = fail_fast
      @profile = profile
      @retry_and_log_flaky_tests = retry_and_log_flaky_tests && !ordered
      @telemetry = Telemetry.from_env
      @events = Queue.new
      @workers = []
      @regular_queue = []
      @multisite_queue = []
      @active_file_runs = {}
      @parked_workers = []
      @failed_records = []
      @filtered_files = Set.new
      @next_file_run_id = 0
    end

    def run
      files = selected_files
      ids, startup_error = resolve_workers(files)
      if !startup_error
        prepare_queues(files:, ids:)
        @claims_dir = Dir.mktmpdir("turbo_rspec_claims-") if !@ordered && files.any?
      end

      previous_signals = install_signal_handlers
      @telemetry&.record_start(seed: @seed, files: files)
      if @retry_and_log_flaky_tests
        Flaky::Manager.remove_flaky_tests
        @reporter.add_formatter(Flaky::FailuresLoggerFormatter.new)
      end
      @reporter.start

      if startup_error
        infrastructure_error(startup_error)
      else
        ids.each do |worker_id|
          start_worker(worker_id)
          break if @error
        end
        handle_events
        stop_workers
        if !@error && !@interrupted && !@stopped_on_failure && unfinished_work?
          infrastructure_error("RSpec workers finished with unclaimed work.")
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
      assign_replay_commands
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
      FileUtils.remove_entry(@claims_dir) if @claims_dir && Dir.exist?(@claims_dir)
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
      files = configuration.files_to_run.map { |file| relative_path(file) }.uniq
      rules = configuration.inclusion_filter.rules
      @filtered_files =
        %i[locations ids]
          .flat_map { |key| rules.fetch(key, {}).keys }
          .map { |file| relative_path(file) }
          .to_set
      files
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

    def start_worker(worker_id)
      channel, child_channel = UNIXSocket.pair
      env = {
        "TEST_ENV_NUMBER" => (worker_id unless @ordered || worker_id == "multisite"),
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

      worker =
        WorkerConnection.new(id: worker_id, file_entries: [], channel: channel, process: process)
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
          finish_file_run(worker)
          dispatch(worker)
        when "loaded"
          record_loaded(
            worker,
            example_ids: event.fetch(:example_ids),
            example_digest: event.fetch(:example_digest),
          )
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
          finish_file_run(worker, verify_count: false)
          dispatch_parked_workers unless @error || @interrupted || @stopped_on_failure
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
      if worker.id == "multisite" || @ordered
        queue = worker.id == "multisite" ? @multisite_queue : @regular_queue
        files = queue.shift(worker.id == "multisite" ? queue.size : 1)
        worker.files = files.presence
        files.each do |file|
          worker.file_entries << { file:, file_run: nil, ids: [] }
          @telemetry&.record_claim(worker.id, file:)
        end
        send_command(worker, files:)
        return
      end

      if (file = @regular_queue.shift)
        @next_file_run_id += 1
        file_run =
          FileRun.new(
            id: @next_file_run_id,
            file:,
            claim_prefix: File.join(@claims_dir, @next_file_run_id.to_s),
            claimed_at: monotonic_now,
            setup_seconds: 0.0,
            reported_ids: Set.new,
            total_example_seconds: 0.0,
            active_workers: 1,
            workers: Set[worker.id],
          )
        @active_file_runs[file] = file_run
        assign_file_run(worker, file_run:)
      else
        @parked_workers << worker
        dispatch_parked_workers
      end
    end

    def assign_file_run(worker, file_run:)
      worker.file_run = file_run
      worker.files = [file_run.file]
      worker.file_entries << { file: file_run.file, file_run:, ids: [] }
      @telemetry&.record_claim(worker.id, file: file_run.file)
      send_command(worker, files: [file_run.file], claim_prefix: file_run.claim_prefix)
    end

    def finish_file_run(worker, verify_count: true)
      file_run = worker.file_run
      return unless file_run

      worker.file_run = nil
      worker.files = nil
      file_run.active_workers -= 1
      return if file_run.active_workers.positive?

      @active_file_runs.delete(file_run.file)
      return unless verify_count && file_run.expected_ids
      return if @error || @interrupted || @stopped_on_failure || @non_example_errors
      return if file_run.reported_ids == file_run.expected_ids

      infrastructure_error(
        "Expected #{file_run.expected_ids.size} examples for #{file_run.file}, but #{file_run.reported_ids.size} ran.",
      )
    end

    def record_loaded(worker, example_ids:, example_digest:)
      file_run = worker.file_run
      return unless file_run

      if file_run.example_ids.nil?
        file_run.example_ids = example_ids
        file_run.example_digest = example_digest
        file_run.expected_ids = example_ids.to_set
      elsif file_run.example_ids != example_ids
        first_diff =
          file_run.example_ids.zip(example_ids).find { |expected, actual| expected != actual } ||
            [file_run.example_ids[example_ids.length], example_ids[file_run.example_ids.length]]
        infrastructure_error(
          "Inconsistent example IDs loaded for #{file_run.file}: expected #{first_diff[0].inspect}, got #{first_diff[1].inspect}.",
        )
        return
      elsif file_run.example_digest != example_digest
        infrastructure_error("Inconsistent example definitions loaded for #{file_run.file}.")
        return
      end

      dispatch_parked_workers unless @error || @interrupted || @stopped_on_failure
    end

    def dispatch_parked_workers
      return if @parked_workers.empty? || @regular_queue.any?

      loop do
        dispatched = false
        @parked_workers.dup.each do |worker|
          if (file_run = joinable_file_run_for(worker))
            @parked_workers.delete(worker)
            file_run.active_workers += 1
            file_run.workers.add(worker.id)
            assign_file_run(worker, file_run:)
            dispatched = true
          elsif @active_file_runs.values.all? { |run| run.workers.include?(worker.id) }
            @parked_workers.delete(worker)
            worker.files = nil
            send_command(worker, files: [])
            dispatched = true
          end
        end
        break unless dispatched
      end
    end

    def joinable_file_run_for(worker)
      best_run = nil
      best_remaining_seconds = 0.0

      @active_file_runs.each_value do |file_run|
        next if file_run.workers.include?(worker.id)
        reported_count = file_run.reported_ids.size
        next unless file_run.expected_ids && reported_count.positive?

        remaining_examples = file_run.expected_ids.size - reported_count
        next if remaining_examples <= file_run.active_workers

        avg_example_seconds = file_run.total_example_seconds / reported_count
        remaining_seconds_per_worker =
          (avg_example_seconds * remaining_examples) / file_run.active_workers
        next if remaining_seconds_per_worker <= file_run.setup_seconds + avg_example_seconds

        if remaining_seconds_per_worker > best_remaining_seconds
          best_remaining_seconds = remaining_seconds_per_worker
          best_run = file_run
        end
      end

      best_run
    end

    def monotonic_now
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    def send_command(worker, **command)
      worker.channel.puts(JSON.generate(command))
    rescue Errno::EPIPE, Errno::ECONNRESET => error
      infrastructure_error("Cannot dispatch to RSpec worker #{worker.id}: #{error.message}")
    end

    def record_example(worker, event:)
      status = event.fetch(:type)
      example_data = event.fetch(:example)
      example_id = example_data["id"]
      if (file_run = worker.file_run)
        if example_id && !file_run.reported_ids.add?(example_id)
          infrastructure_error("Duplicate example #{example_id} reported for #{file_run.file}.")
          return
        end
        run_time = example_data.dig("execution_result", "run_time").to_f
        if file_run.first_result_at.nil?
          now = monotonic_now
          file_run.first_result_at = now
          file_run.setup_seconds = [now - file_run.claimed_at - run_time, 0.0].max
        end
        file_run.total_example_seconds += run_time
      end
      entry = file_entry_for(worker, example_id:)
      if entry
        scoped_id = example_id&.[](/\[([^\]]+)\]\z/, 1)
        entry[:ids] << scoped_id if scoped_id
      end

      example = FakeExample.from_obj(example_data, process_id: worker.id, command_string: nil)
      if status == "example_failed"
        entry_index =
          if worker.id == "multisite"
            worker.file_entries.length - 1
          else
            worker.file_entries.rindex(entry) || (worker.file_entries.length - 1)
          end
        @failed_records << {
          example:,
          worker:,
          entry_index:,
          ids_count: entry&.[](:ids)&.length || 0,
        }
      end
      @reporter.public_send(status, example)
      if status == "example_failed" && @fail_fast && @reporter.failed_examples.size >= @fail_fast &&
           unfinished_work?
        @stopped_on_failure = true
        @reporter.message("Stopping turbo RSpec after #{@reporter.failed_examples.size} failures.")
        return
      end

      dispatch_parked_workers unless @error || @interrupted || @stopped_on_failure
    end

    def file_entry_for(worker, example_id:)
      if worker.id == "multisite" && example_id
        example_file = example_id.sub(/\[[^\]]+\]\z/, "")
        normalized = relative_path(example_file)
        worker.file_entries.reverse_each.find { |entry| entry[:file] == normalized }
      else
        worker.file_entries.last
      end
    end

    def assign_replay_commands
      @failed_records
        .group_by { |record| [record[:worker], record[:entry_index]] }
        .each do |(worker, entry_index), records|
          max_ids_count = records.map { |record| record[:ids_count] }.max
          command = replay_command(worker, entry_index:, ids_count: max_ids_count)
          records.each { |record| record[:example].command_string = command }
        end
    end

    def replay_command(worker, entry_index:, ids_count:)
      command =
        if worker.id == "multisite"
          %w[bin/rspec --tag type:multisite]
        else
          %w[bin/turbo_rspec --ordered]
        end
      command.push("--seed", @seed)
      selectors =
        worker
          .file_entries
          .first(entry_index + 1)
          .each_with_index
          .filter_map do |entry, index|
            file_run = entry[:file_run]
            ids =
              if worker.id != "multisite" && index == entry_index
                entry[:ids].first(ids_count)
              else
                entry[:ids]
              end
            if (file_run && file_run.workers.size > 1) || @filtered_files.include?(entry[:file])
              "#{entry[:file]}[#{ids.join(",")}]" if ids.any?
            else
              entry[:file]
            end
          end
      command << "--" if selectors.any? { |path| path.start_with?("-") }
      Shellwords.join(command + selectors)
    end

    def unfinished_work?
      @workers.any?(&:files) || @regular_queue.any? || @multisite_queue.any? ||
        @active_file_runs.any?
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
