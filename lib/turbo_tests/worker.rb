# frozen_string_literal: true

require "digest"
require "socket"
require_relative "../turbo_tests"
require_relative "json_example"
require_relative "json_rows_formatter"

module TurboTests
  class Worker
    module ExampleGroupOrdering
      def ordering_strategy
        strategy = super
        worker = Worker.current
        if worker&.claiming_group?(self)
          ClaimingOrder.new(group: self, strategy:, worker:)
        elsif worker&.explicit_order_group?(self)
          ExplicitIdOrder.new(strategy:, worker:)
        else
          strategy
        end
      end
    end
    private_constant :ExampleGroupOrdering

    class ClaimingOrder
      def initialize(group:, strategy:, worker:)
        @group = group
        @strategy = strategy
        @worker = worker
      end

      def order(items)
        return items if items.empty?

        if items.equal?(@group.children)
          @worker.order_groups(@worker.ordered_children(@group, strategy: @strategy))
        elsif items.equal?(@group.filtered_examples)
          @worker.order_examples(@worker.ordered_examples(@group, strategy: @strategy))
        elsif items.first.is_a?(Class)
          @worker.order_groups(@strategy.order(items))
        else
          @worker.order_examples(@strategy.order(items))
        end
      end
    end
    private_constant :ClaimingOrder

    class ExplicitIdOrder
      def initialize(strategy:, worker:)
        @strategy = strategy
        @worker = worker
      end

      def order(items)
        return items if items.empty?

        @worker.order_by_explicit_ids(@strategy.order(items))
      end
    end
    private_constant :ExplicitIdOrder

    class << self
      attr_accessor :current
    end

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
      @ordered = setup.fetch("ordered")
      args = ["--order", "random:#{setup.fetch("seed")}", "--", *setup.fetch("selectors")]
      options = RSpec::Core::ConfigurationOptions.new(args)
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

      if defined?(ActiveRecord::Base) && pending_migrations?
        send_event(type: "pending_migrations")
        return finish(success: true)
      end

      unless RSpec::Core::ExampleGroup.singleton_class < ExampleGroupOrdering
        RSpec::Core::ExampleGroup.singleton_class.prepend(ExampleGroupOrdering)
      end
      self.class.current = self

      @configuration.reporter.report(nil) { |reporter| run_files(reporter) }
      return 1 if @disconnected

      @world.__send__(:fail_if_config_and_cli_options_invalid)
      @rspec_runner.__send__(:persist_example_statuses)
      finish(success: !stopped?)
    ensure
      self.class.current = nil if self.class.current == self
      @telemetry_output&.close
      @channel.close
    end

    def claiming_group?(group)
      !@claim_prefix.nil? && @current_groups&.include?(group)
    end

    def explicit_order_group?(group)
      !@explicit_id_positions.nil? && @current_groups&.include?(group)
    end

    def ordered_examples(group, strategy:)
      @ordered_examples.fetch(group) do
        @ordered_examples[group] = strategy.order(group.filtered_examples).to_a
      end
    end

    def ordered_children(group, strategy:)
      @ordered_children.fetch(group) do
        @ordered_children[group] = strategy.order(group.children).to_a
      end
    end

    def order_by_explicit_ids(items)
      return items unless @explicit_id_positions

      fallback = @explicit_id_positions.size
      items
        .each_with_index
        .sort_by do |item, index|
          position =
            if item.is_a?(Class)
              item
                .descendant_filtered_examples
                .filter_map { |example| @explicit_id_positions[scoped_id(example)] }
                .min || fallback
            else
              @explicit_id_positions[scoped_id(item)] || fallback
            end
          [position, index]
        end
        .map(&:first)
    end

    def order_groups(ordered_groups)
      return ordered_groups unless @claim_prefix

      Enumerator.new do |yielder|
        deferred = []
        ordered_groups.each do |group|
          break if @world.wants_to_quit
          next if group.descendant_filtered_examples.empty?

          if claim_group?(group)
            yielder << group if claim?(group)
          else
            deferred << group
          end
        end

        deferred.each do |group|
          break if @world.wants_to_quit

          yielder << group if claim?(group)
        end
      end
    end

    def order_examples(ordered_examples)
      return ordered_examples unless @claim_prefix

      Enumerator.new do |yielder|
        ordered_examples.each do |example|
          break if @world.wants_to_quit

          yielder << example if claimed?(example)
        end
      end
    end

    private

    def pending_migrations?
      # The connection pool's paths omit plugin and post deployment migrations.
      paths = ActiveRecord::Tasks::DatabaseTasks.migrations_paths
      ActiveRecord::MigrationContext.new(paths).needs_migration?
    end

    def read_command
      line = @channel.gets
      JSON.parse(line) if line
    end

    def send_event(**event)
      @channel.puts(JSON.generate(event))
    end

    def run_files(reporter)
      files, claim_prefix = next_batch
      return if files.empty?

      groups = load_groups(files, claim_prefix:)
      return if stopped?

      started_hooks = before_suite_hooks.dup
      @configuration.with_suite_hooks do
        until stopped?
          run_groups(groups, reporter:)
          break if stopped?

          files, claim_prefix = next_batch
          break if files.empty?

          groups = load_groups(files, claim_prefix:)
          run_late_suite_hooks(started_hooks) unless stopped?
        end
      end
    end

    def next_batch
      send_event(type: "ready")
      command = read_command
      if command
        [command.fetch("files"), command["claim_prefix"]]
      else
        @disconnected = true
        [[], nil]
      end
    end

    def load_groups(files, claim_prefix:)
      @claim_prefix = nil
      @claim_numbers = {}
      @group_claim_numbers = {}
      @claims = {}
      @group_claims = {}
      @ordered_examples = {}
      @ordered_children = {}
      @explicit_id_positions = nil

      offset = @world.example_groups.length
      files.each do |file|
        path = File.expand_path(file)
        @configuration.__send__(:load_file_handling_errors, :load, path)
        @configuration.loaded_spec_files << path
        break if stopped?
      end
      return [] if stopped?

      @world.instance_variable_set(:@descending_declaration_line_numbers_by_file, nil)
      groups = @world.example_groups.drop(offset)
      @current_groups = groups.flat_map(&:descendants).to_set
      @current_groups.each do |group|
        next if @ordered
        group.filtered_examples.select! do |example|
          multisite = Array(example.metadata[:type]).any? { |type| type.to_s == "multisite" }
          multisite == @multisite
        end
      end

      if claim_prefix
        @claim_prefix = claim_prefix
        group_index = 0
        example_ids = []
        digest = Digest::SHA256.new
        @current_groups.each do |group|
          @group_claim_numbers[group] = group_index
          group_index += 1
          group.filtered_examples.each do |example|
            @claim_numbers[example] = example_ids.length
            example_ids << example.id
            digest << "#{example.id}\0#{example.location}\0#{example.full_description}\n"
          end
        end
        send_event(type: "loaded", example_ids:, example_digest: digest.hexdigest)
      elsif @ordered && files.size == 1
        key = RSpec::Core::Metadata.relative_path(File.expand_path(files.first))
        ids = @configuration.inclusion_filter.rules.dig(:ids, key)
        @explicit_id_positions = ids.each_with_index.to_h if ids && ids.size > 1
      end

      ordered = @configuration.ordering_registry.fetch(:global).order(groups)
      @explicit_id_positions ? order_by_explicit_ids(ordered) : ordered
    end

    def run_groups(groups, reporter:)
      order_groups(groups).each do |group|
        break if stopped?

        group.run(reporter)
        @world.non_example_failure = false if @world.non_example_failure
      end
    end

    def claimed?(example)
      return true unless @claim_prefix

      number = @claim_numbers[example]
      return false unless number

      @claims.fetch(number) { @claims[number] = create_claim_file("#{@claim_prefix}-e-#{number}") }
    end

    def claim_group?(group)
      number = @group_claim_numbers[group]
      return false unless number

      @group_claims.fetch(number) do
        @group_claims[number] = create_claim_file("#{@claim_prefix}-g-#{number}")
      end
    end

    def group_claimed_by_other?(group)
      number = @group_claim_numbers[group]
      return false unless number
      return false if @group_claims[number]

      File.exist?("#{@claim_prefix}-g-#{number}")
    end

    def claim?(group)
      examples = group.descendant_filtered_examples
      return false if examples.empty?
      return true if examples.any? { |example| @claims[@claim_numbers[example]] }

      claim_first_in_group(group)
    end

    def claim_first_in_group(group)
      strategy = raw_ordering_strategy(group)
      return true if ordered_examples(group, strategy:).any? { |example| claimed?(example) }

      deferred = []
      ordered_children(group, strategy:).each do |child|
        next if child.descendant_filtered_examples.empty?

        if group_claimed_by_other?(child)
          deferred << child
        elsif claim_group?(child)
          return true if claim_first_in_group(child)
        else
          deferred << child
        end
      end

      deferred.any? { |child| claim_first_in_group(child) }
    end

    def scoped_id(example)
      example.id[/\[([^\]]+)\]\z/, 1]
    end

    def raw_ordering_strategy(group)
      order = group.metadata.fetch(:order, :global)
      registry = @configuration.ordering_registry
      registry.fetch(order) { registry.fetch(:global) }
    end

    def create_claim_file(path)
      File.open(path, File::CREAT | File::EXCL | File::WRONLY) { true }
    rescue Errno::EEXIST
      false
    end

    def current_example?(example)
      @current_groups&.include?(example.example_group) && claimed?(example)
    end

    def report_example?(example)
      return false unless current_example?(example)
      if example.execution_result.status == :failed &&
           @configuration.example_status_persistence_file_path
        @rspec_runner.__send__(:persist_example_statuses)
      end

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
      @world.wants_to_quit || @world.non_example_failure || @world.rspec_is_quitting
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
