# frozen_string_literal: true

module TurboTests
  # Opt-in diagnostics printed to the job log. Each RSpec process writes
  # per-example rows through TestTelemetry::Formatter
  # (spec/support/test_telemetry.rb); this prints what each process was given
  # and, after the run, how it went.
  #
  # All `*_at` values are CLOCK_MONOTONIC seconds, comparable across the
  # processes of one run.
  class Telemetry
    DIR = "tmp/test-telemetry"
    PREFIX = "[telemetry]"

    RECORDED_ENV =
      /\A(?:DISCOURSE_SYSTEM_TEST_\w+|PARALLEL_TEST_PROCESSORS|LOAD_PLUGINS|RUBY_YJIT_ENABLE|GITHUB_RUN_ID|GITHUB_RUN_ATTEMPT|RUNNER_NAME)\z/
    CGROUP_FILES = %w[cpu.max cpuset.cpus.effective memory.max].freeze
    SUMMARIZED_TIMINGS = %w[teardown_reset driver_reset hard_reset context_create visit].freeze

    def self.from_env
      new if ENV["DISCOURSE_TEST_TELEMETRY"] == "1"
    rescue StandardError => e
      STDERR.puts "Test telemetry disabled: #{e.class}: #{e.message}"
      nil
    end

    def self.now
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    def initialize
      @processes = {}
      FileUtils.rm_rf(DIR)
      FileUtils.mkdir_p(DIR)
    end

    def rspec_args(process_id)
      ["--format", "TestTelemetry::Formatter", "--out", examples_path(process_id)]
    end

    def examples_path(process_id)
      "#{DIR}/examples-#{process_id}.jsonl"
    end

    def env(process_id)
      { "DISCOURSE_TEST_TELEMETRY_PROCESS" => process_id.to_s }
    end

    def record_start(seed:, files:)
      safely do
        group("run") do
          line(
            seed:,
            started_at: self.class.now,
            git: git("rev-parse", "HEAD", "HEAD^{tree}")&.split("\n"),
            ruby: RUBY_DESCRIPTION,
            yjit: defined?(RubyVM::YJIT) && RubyVM::YJIT.enabled?,
            nprocessors: Etc.nprocessors,
            cgroup: CGROUP_FILES.to_h { [_1, read("/sys/fs/cgroup/#{_1}")] },
            env: ENV.select { |name, _| RECORDED_ENV.match?(name) },
            files: files.size,
          )
        end
      end
    end

    def process_spawned(process_id)
      @processes[process_id.to_s] = { files: [], spawned_at: self.class.now }
    end

    def record_ready(process_id, at:)
      @processes.fetch(process_id.to_s)[:ready_at] = at
    end

    def record_dispatch(process_id, assignment:, immediate:)
      process = @processes.fetch(process_id.to_s)
      wait_ms = (self.class.now - process.delete(:ready_at)) * 1000
      process[:dispatch_wait_ms] = process.fetch(:dispatch_wait_ms, 0) + wait_ms
      return unless assignment

      file = assignment.fetch(:file)
      files = process.fetch(:files)
      files << file unless files.last == file
      return unless assignment.fetch(:type) == "example"

      process[:example_claims] = process.fetch(:example_claims, 0) + 1
      if immediate
        process[:ready_example_claims] = process.fetch(:ready_example_claims, 0) + 1
        process[:max_ready_example_dispatch_ms] = [
          wait_ms,
          process.fetch(:max_ready_example_dispatch_ms, 0),
        ].max
      end
    end

    def process_exited(process_id, status)
      @processes[process_id.to_s]&.merge!(exited_at: self.class.now, exit_status: status)
    end

    def process_finished(process_id)
      @processes[process_id.to_s]&.store(:finished_at, self.class.now)
    end

    # Kept apart from the job conclusion, which a successful retry can turn green.
    def record_first_pass(failed_examples:, error:)
      @first_pass = {
        finished_at: self.class.now,
        error_outside_examples: error,
        failed: failed_examples.map(&:location_rerun_argument),
      }
    end

    def record_retry(locations)
      @retry = { started_at: self.class.now, locations: }
      success = yield
      @retry.merge!(finished_at: self.class.now, success:)
      success
    end

    def finish
      safely do
        rows =
          Dir
            .glob("#{DIR}/examples-*.jsonl")
            .to_h { [_1[/examples-(.+)\.jsonl/, 1], read_rows(_1)] }

        group("examples") do
          rows.each do |process_id, process_rows|
            process_rows.each { line(process: process_id, **_1) }
          end
        end

        group("processes") do
          @processes.each do |process_id, process|
            boot = rows[process_id]&.find { _1[:type] == "process" }
            line(process: process_id, **process, booted_at: boot&.dig(:started_at))
          end
          line(first_pass: @first_pass, retry: @retry)
        end

        examples = rows.except("retry").values.flatten.select { _1[:type] == "example" }
        puts summary(examples).map { "#{PREFIX} #{_1}" }
      end
    end

    private

    def summary(examples)
      timings = Hash.new { |hash, name| hash[name] = { n: 0, s: 0.0 } }
      resets = Hash.new(0)
      reuse_failures = Hash.new(0)

      examples.each do |example|
        example[:timings]
          .slice(*SUMMARIZED_TIMINGS.map(&:to_sym))
          .each do |name, timing|
            timings[name][:n] += timing[:n]
            timings[name][:s] += timing[:s]
          end
        example[:events].each do |event|
          next if event[:name] != "driver_reset"
          resets["#{event[:explicit] ? "explicit" : "teardown"} #{event[:outcome]}"] += 1
        end
        failure = example.dig(:values, :reuse_failure)
        reuse_failures[failure] += 1 if failure
      end

      walls =
        @processes.filter_map do |process_id, process|
          next if process_id == "multisite" || !process[:finished_at]
          (process[:finished_at] - process[:spawned_at]).round(2)
        end

      [
        "worker wall min/median/max: #{walls.min} / #{median(walls.sort)} / #{walls.max}",
        *timings.map do |name, timing|
          "#{name}: #{timing[:n]} calls, #{timing[:s].round(1)}s total, #{(timing[:s] / timing[:n]).round(3)}s mean"
        end,
        *resets.sort_by { -_2 }.map { |outcome, count| "reset #{outcome}: #{count}" },
        *reuse_failures.sort_by { -_2 }.map { |reason, count| "reuse failure #{reason}: #{count}" },
      ]
    end

    def median(sorted)
      return if sorted.empty?
      middle = sorted.size / 2
      sorted.size.odd? ? sorted[middle] : ((sorted[middle - 1] + sorted[middle]) / 2.0).round(2)
    end

    def group(name)
      STDOUT.puts ENV["GITHUB_ACTIONS"] ? "::group::Test telemetry: #{name}" : "#{PREFIX} #{name}"
      yield
    ensure
      STDOUT.puts "::endgroup::" if ENV["GITHUB_ACTIONS"]
    end

    def line(**data)
      STDOUT.puts "#{PREFIX} #{data.to_json}"
    end

    # A killed process can leave a partial last line.
    def read_rows(path)
      File
        .foreach(path)
        .filter_map do |row|
          JSON.parse(row, symbolize_names: true)
        rescue JSON::ParserError
          nil
        end
    end

    # Telemetry must never decide or hide the outcome of a test run.
    def safely
      yield
    rescue StandardError => e
      STDERR.puts "Test telemetry failed: #{e.class}: #{e.message}"
    end

    def read(path)
      File.read(path).strip if File.exist?(path)
    end

    def git(*args)
      output, status = Open3.capture2("git", *args, err: File::NULL)
      output.strip if status.success?
    rescue SystemCallError
      nil
    end
  end
end
