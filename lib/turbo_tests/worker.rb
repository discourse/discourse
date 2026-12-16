# frozen_string_literal: true

require "socket"
require "digest"
require_relative "../turbo_tests"
require_relative "json_example"
require_relative "json_rows_formatter"

module TurboTests
  class Worker
    def initialize(channel)
      @channel = channel
      @channel.close_on_exec = true
      @channel.sync = true
      @configuration = RSpec.configuration
      @world = RSpec.world
    end

    def run
      send_event(type: "boot")
      return 1 unless setup = read_command

      @multisite = setup.fetch("multisite")
      @report_example_counts = setup.fetch("report_example_counts")
      @replay_order = setup["replay_order"]
      @replay_ids = @replay_order&.to_set
      args = ["--order", "random:#{setup.fetch("seed")}", "--", *setup.fetch("selectors")]
      options = configuration_options(args:, replay_setup: setup["replay_setup"])
      return finish(success: false) unless options

      options.options.delete(:formatters)

      RSpec::Core::Runner.disable_autorun!
      @configuration.define_singleton_method(:filter_run_when_matching) do |*filters|
        if files_to_run.size > 1
          raise ArgumentError,
                "Use bin/rspec for filter_run_when_matching across multiple files. " \
                  "bin/turbo_rspec starts examples before it loads every file."
        end
        super(*filters)
      end
      @configuration.add_formatter(JsonRowsFormatter.new(@channel, &method(:report_example?)))
      @rspec_runner = RSpec::Core::Runner.new(options)
      @rspec_runner.configure($stderr, $stdout)
      @configuration.fail_fast = false
      if telemetry_path = setup["telemetry_path"]
        @telemetry_output = File.open(telemetry_path, "w")
        @configuration.add_formatter(
          TestTelemetry::Formatter.new(
            @telemetry_output,
            example_filter: method(:current_example?),
          ),
        )
      end
      @configuration.files_to_run
      return finish(success: false) if stopped?

      plugins =
        defined?(Discourse) ? Discourse.plugins.map { |plugin| File.dirname(plugin.path) } : []
      send_event(type: "setup", digest: @setup_digest, plugins:)
      if defined?(ActiveRecord::Base) && pending_migrations?
        send_event(type: "pending_migrations")
        return finish(success: true)
      end

      @configuration.reporter.report(nil) { |reporter| run_files(reporter) }

      unless @replay_order.nil? || @replay_order.empty? || @replay_error
        @replay_error = "Replay ended before reaching #{@replay_order.first}."
      end
      send_event(type: "message", message: @replay_error) if @replay_error
      @world.__send__(:fail_if_config_and_cli_options_invalid)
      @rspec_runner.__send__(:persist_example_statuses)
      finish(success: !failed_run?)
    ensure
      @telemetry_output&.close
      @channel.close
    end

    private

    def pending_migrations?
      # The connection pool's paths omit plugin and post deployment migrations.
      paths = ActiveRecord::Tasks::DatabaseTasks.migrations_paths
      ActiveRecord::MigrationContext.new(paths).needs_migration?
    end

    def configuration_options(args:, replay_setup:)
      unless @replay_order
        options = RSpec::Core::ConfigurationOptions.new(args)
        @setup_digest = setup_digest(options)
        return options
      end

      # Ignore personal filters and dry runs. Only restore local load paths and
      # helpers when they match the original worker's setup.
      spec_opts = ENV.delete("SPEC_OPTS")
      project = RSpec::Core::ConfigurationOptions.new(["--options", ".rspec", *args])
      return project unless replay_setup && setup_digest(project) != replay_setup

      begin
        ENV["SPEC_OPTS"] = spec_opts
        local = RSpec::Core::ConfigurationOptions.new(args)
      ensure
        ENV.delete("SPEC_OPTS")
      end
      if setup_digest(local) == replay_setup
        project.options.merge!(local.options.slice(:libs, :requires))
        return project
      end

      send_event(
        type: "message",
        message: "Replay requires the original RSpec load paths and required helpers.",
      )
      nil
    end

    def setup_digest(options)
      Digest::SHA256.hexdigest(JSON.generate(options.options.values_at(:libs, :requires)))
    end

    def read_command
      line = @channel.gets
      JSON.parse(line) if line
    end

    def send_event(**event)
      @channel.puts(JSON.generate(event))
    end

    def run_files(reporter)
      files = next_files
      return if files.empty?

      groups = load_groups(files)
      return if stopped?

      started_hooks = before_suite_hooks.dup
      @configuration.with_suite_hooks do
        until stopped?
          run_groups(groups, reporter:)
          break if failed_run?

          files = next_files
          break if files.empty?

          groups = load_groups(files)
          run_late_suite_hooks(started_hooks) unless stopped?
        end
      end
    end

    def next_files
      send_event(type: "ready")
      read_command.fetch("files")
    end

    def load_groups(files)
      offset = @world.example_groups.length
      files.each do |file|
        path = File.expand_path(file)
        @configuration.__send__(:load_file_handling_errors, :load, path)
        @configuration.loaded_spec_files << path
        break if stopped?
      end
      @world.instance_variable_set(:@descending_declaration_line_numbers_by_file, nil)
      groups = @world.example_groups.drop(offset)
      @current_groups = groups.flat_map(&:descendants).to_set
      counts = Hash.new(0) if @report_example_counts
      @current_groups.each do |group|
        file = group.metadata[:rerun_file_path]&.delete_prefix("./") if counts
        group.filtered_examples.select! do |example|
          multisite = Array(example.metadata[:type]).any? { |type| type.to_s == "multisite" }
          counts[file] += 1 if file && !multisite
          multisite == @multisite && (!@replay_ids || @replay_ids.include?(example.id))
        end
      end
      send_event(type: "example_counts", counts:) if counts
      @configuration.ordering_registry.fetch(:global).order(groups)
    end

    def run_groups(groups, reporter:)
      groups.each do |group|
        break if stopped?

        group.run(reporter)
        @world.non_example_failure = false if @world.non_example_failure
      end
    end

    def current_example?(example)
      @current_groups&.include?(example.example_group)
    end

    def report_example?(example)
      return false unless current_example?(example)
      if example.execution_result.status == :failed &&
           @configuration.example_status_persistence_file_path
        @rspec_runner.__send__(:persist_example_statuses)
      end

      return true unless @replay_order
      return false if @replay_order.empty? || @replay_error

      raise "Replay cannot run in RSpec dry run mode." if @configuration.dry_run?
      expected_id = @replay_order.shift
      if expected_id != example.id
        @replay_error = "Replay expected #{expected_id} but ran #{example.id}."
      elsif @replay_order.empty? && example.execution_result.status == :pending
        @replay_error =
          "Replay target #{example.id} was pending: #{example.execution_result.pending_message}"
      end
      @world.wants_to_quit = true if @replay_error || @replay_order.empty?
      true
    end

    def before_suite_hooks
      @configuration.instance_variable_get(:@before_suite_hooks)
    end

    def run_late_suite_hooks(started_hooks)
      return if @configuration.dry_run? || before_suite_hooks.size == started_hooks.size

      scope = RSpec.current_scope
      begin
        RSpec.current_scope = :before_suite_hook
        (before_suite_hooks - started_hooks).each do |hook|
          @configuration.__send__(:run_suite_hooks, "a `before(:suite)` hook", [hook])
          started_hooks << hook
          break if stopped?
        end
      ensure
        RSpec.current_scope = scope
      end
    end

    def stopped?
      @world.wants_to_quit || failed_run?
    end

    def failed_run?
      @world.non_example_failure || @world.rspec_is_quitting || @replay_error ||
        (@world.wants_to_quit && @replay_order&.empty? != true)
    end

    def finish(success:)
      send_event(
        type: "worker_finished",
        success: success,
        fail_if_no_examples: @configuration.fail_if_no_examples,
        empty_filter_fallback:
          @configuration.run_all_when_everything_filtered? && !@configuration.only_failures? &&
            !@configuration.inclusion_filter.empty?,
      )
      success ? 0 : 1
    end
  end
end

if $PROGRAM_NAME == __FILE__
  worker = TurboTests::Worker.new(UNIXSocket.for_fd(3))
  exit(worker.run)
end
