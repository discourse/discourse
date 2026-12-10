# frozen_string_literal: true

module TurboTests
  class ExampleExecution
    def initialize(reporter)
      @reporter = reporter
      @groups = []
    end

    def run(example)
      group = example.example_group
      select_group(group)
      return if RSpec.world.non_example_failure

      if @setup_error.is_a?(RSpec::Core::Pending::SkipDeclaredInExample)
        example.skip_with_exception(@reporter, @setup_error)
      elsif @setup_error
        example.fail_with_exception(@reporter, @setup_error)
      else
        instance = group.new(example.inspect_output)
        group.set_ivars(instance, group.before_context_ivars)
        example.run(instance, @reporter)
      end
    end

    def close
      close_group until @groups.empty?
    end

    private

    def select_group(group)
      ancestors = group.parent_groups.reverse
      close_group until @groups.empty? || @groups.last == ancestors[@groups.length - 1]
      return if @setup_error || RSpec.world.non_example_failure

      ancestors
        .drop(@groups.length)
        .each do |ancestor|
          open_group(ancestor)
          break if @setup_error
        end
    end

    def open_group(group)
      @groups << group
      @reporter.example_group_started(group)
      RSpec.current_scope = :before_context_hook
      group.run_before_context_hooks(group.new("before(:context) hook"))
    rescue RSpec::Support::AllExceptionsExceptOnesWeMustNotRescue => error
      @setup_error = error
      @setup_error_group = group
    end

    def close_group
      non_example_failure = RSpec.world.non_example_failure
      group = @groups.pop
      if group == @setup_error_group
        @setup_error = nil
        @setup_error_group = nil
      end
      RSpec.current_scope = :after_context_hook
      group.run_after_context_hooks(group.new("after(:context) hook"))
    ensure
      RSpec.world.non_example_failure = non_example_failure
      @reporter.example_group_finished(group)
    end
  end
end
