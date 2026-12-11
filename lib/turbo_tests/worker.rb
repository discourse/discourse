# frozen_string_literal: true

require "socket"
require "digest"
require "json"
require "bundler/setup"
require "rspec"

require_relative "example_execution"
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
      @examples = {}
    end

    def run
      send_event(type: "boot")
      return 1 unless setup = read_command

      @multisite = setup.fetch("multisite")
      @replay_target = setup["replay_target"]
      options =
        RSpec::Core::ConfigurationOptions.new(
          ["--order", "random:#{setup.fetch("seed")}", "--", *setup.fetch("selectors")],
        )
      options.options.delete(:formatters)

      RSpec::Core::Runner.disable_autorun!
      @configuration.add_formatter(JsonRowsFormatter.new(@channel))
      @rspec_runner = RSpec::Core::Runner.new(options)
      @rspec_runner.configure($stderr, $stdout)
      @configuration.fail_fast = false
      if telemetry_path = setup["telemetry_path"]
        @telemetry_output = File.open(telemetry_path, "w")
        @configuration.add_formatter(
          TestTelemetry::Formatter.new(
            @telemetry_output,
            example_filter: ->(example) { example.equal?(@running_example) },
          ),
        )
      end
      @configuration.files_to_run
      return finish(success: false) if stopped?

      command = next_assignment
      completed = command.nil?
      @configuration
        .reporter
        .report(0) do |reporter|
          if command
            @execution = ExampleExecution.new(reporter)
            load_examples(command.fetch("file"))
            unless stopped?
              @started_suite_hooks = before_suite_hooks.dup
              @configuration.with_suite_hooks do
                while command && !stopped?
                  perform(command)
                  break if stopped?

                  command = next_assignment
                end
                completed = !stopped?
              ensure
                @execution.close
              end
            end
          end
        end

      @world.__send__(:fail_if_config_and_cli_options_invalid) unless @examples.empty?
      @rspec_runner.__send__(:persist_example_statuses)
      finish(success: completed)
    ensure
      @telemetry_output&.close
      @channel.close
    end

    private

    def read_command
      line = @channel.gets
      JSON.parse(line) if line
    end

    def send_event(**event)
      @channel.puts(JSON.generate(event))
    end

    def next_assignment
      if @telemetry_output
        send_event(type: "ready", at: Process.clock_gettime(Process::CLOCK_MONOTONIC))
      else
        send_event(type: "ready")
      end
      command = read_command
      command if command && command.fetch("type") != "finish"
    end

    def load_examples(file)
      @examples[file] ||= begin
        @execution.close
        offset = @world.example_groups.length
        path = File.expand_path(file)
        @configuration.__send__(:load_file_handling_errors, :load, path)
        @configuration.loaded_spec_files << path
        @world.instance_variable_set(:@descending_declaration_line_numbers_by_file, nil)

        groups = @world.example_groups.drop(offset)
        examples =
          @configuration
            .ordering_registry
            .fetch(:global)
            .order(groups)
            .flat_map { |group| ordered_examples(group) }
            .index_by { |example| example.id }
        [groups, examples]
      end
    end

    def ordered_examples(group)
      order = group.ordering_strategy
      examples =
        group.filtered_examples.select do |example|
          multisite = Array(example.metadata[:type]).any? { |type| type.to_s == "multisite" }
          multisite == @multisite
        end
      order.order(examples) +
        order.order(group.children).flat_map { |child| ordered_examples(child) }
    end

    def perform(command)
      file = command.fetch("file")
      @execution.close if command.fetch("type") == "discover"
      groups, examples = load_examples(file)
      run_late_suite_hooks(@started_suite_hooks) unless stopped?
      return if stopped?

      case command.fetch("type")
      when "discover"
        assignments = discover_assignments(groups, examples)
        send_event(type: "discovered", file: file, assignments:)
      when "example"
        example_id = command.fetch("example_id")
        example = examples[example_id]
        unless example &&
                 Digest::SHA256.hexdigest(example_source(example)) == command["fingerprint"]
          raise "RSpec worker could not match #{example_id} in #{file}."
        end

        run_example(example)
      end
    end

    def discover_assignments(groups, examples)
      return [] if examples.empty?

      # Selectors may hide other generated examples with the same description and source location.
      counts =
        groups
          .flat_map(&:descendants)
          .flat_map(&:examples)
          .map { |example| example_source(example) }
          .tally
      examples.map do |id, example|
        source = example_source(example)
        [id, Digest::SHA256.hexdigest(source), counts.fetch(source) > 1]
      end
    end

    def example_source(example)
      [example.location, example.full_description].join("\0")
    end

    def run_example(example)
      @running_example = example
      @execution.run(example)
      status = example.execution_result.status
      return unless status

      if status == :failed && @configuration.example_status_persistence_file_path
        @rspec_runner.__send__(:persist_example_statuses)
      end

      send_event(
        type: "example_#{status}",
        example: JsonExample.new(example).to_json,
        replay_service: example.metadata[:turbo_rspec_service],
      )
      if @replay_target == example.id && status == :pending
        send_event(
          type: "message",
          message:
            "Replay target #{example.id} was pending: #{example.execution_result.pending_message}",
        )
        @replay_error = true
      end
    ensure
      @running_example = nil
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
      @world.non_example_failure || @world.rspec_is_quitting || @replay_error ||
        @world.wants_to_quit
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
