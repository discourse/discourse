# frozen_string_literal: true

require "bundler/setup"

require "fileutils"
require "json"
require "open3"
require "pg"
require "rspec"
require "active_support/core_ext/hash/keys"
require "active_support/core_ext/object/blank"

require "parallel_tests"

module TurboTests
  ROOT = Pathname.new(File.expand_path("..", __dir__))
  LINE_SUFFIX_PATTERN = /(:\d+)+\z/

  def self.shard_selectors(selectors, index:, total:, base_dir: Dir.pwd)
    base = Pathname.new(base_dir)
    grouped = Hash.new { |hash, key| hash[key] = [] }

    selectors.each do |selector|
      raw_path, suffix =
        if selector.end_with?("]") && selector.include?("[")
          path, ids = RSpec::Core::Example.parse_id(selector)
          [path, "[#{ids}]"]
        else
          line_suffix = selector[LINE_SUFFIX_PATTERN]
          [line_suffix ? selector.delete_suffix(line_suffix) : selector, line_suffix]
        end

      normalized_path =
        Pathname.new(File.expand_path(raw_path, base_dir)).relative_path_from(base).to_s
      normalized_selector = suffix ? "#{normalized_path}#{suffix}" : normalized_path
      grouped[normalized_path] << normalized_selector
    end

    grouped
      .keys
      .sort
      .select
      .with_index { |_, i| (i % total) == (index - 1) }
      .flat_map { |path| grouped[path].uniq }
  end
end

require_relative "turbo_tests/base_formatter"
require_relative "turbo_tests/flaky/failed_example"
require_relative "turbo_tests/flaky/failures_logger_formatter"
require_relative "turbo_tests/flaky/flaky_detector_formatter"
require_relative "turbo_tests/flaky/manager"
require_relative "turbo_tests/process_session"
require_relative "turbo_tests/progress_formatter"
require_relative "turbo_tests/reporter"
require_relative "turbo_tests/runner"
require_relative "turbo_tests/telemetry"
require_relative "turbo_tests/verbose_formatter"

RSpec.configure do |config|
  # this is an unusual config option because it is used by the formatter, not just the runner
  config.full_cause_backtrace = true
  if ENV["DISCOURSE_INCLUDE_GEMS_IN_RSPEC_BACKTRACE"] != "1"
    config.backtrace_exclusion_patterns += [
      %r{\A#{Regexp.escape(TurboTests::ROOT.join("lib/turbo_tests").to_s)}/},
    ]
  end
end

module TurboTests
  class FakeException < Exception
    attr_reader :backtrace, :message, :cause

    def initialize(backtrace, message, cause)
      @backtrace = backtrace
      @message = message
      @cause = cause
    end

    def self.from_obj(obj)
      if obj
        obj = obj.symbolize_keys

        klass = Class.new(FakeException) { define_singleton_method(:name) { obj[:class_name] } }

        klass.new(obj[:backtrace], obj[:message], FakeException.from_obj(obj[:cause]))
      end
    end
  end

  FakeExecutionResult =
    Struct.new(
      :example_skipped?,
      :pending_message,
      :status,
      :pending_fixed?,
      :exception,
      :pending_exception,
    )
  class FakeExecutionResult
    def self.from_obj(obj)
      obj = obj.symbolize_keys
      new(
        obj[:example_skipped?],
        obj[:pending_message],
        obj[:status].to_sym,
        obj[:pending_fixed?],
        FakeException.from_obj(obj[:exception]),
        FakeException.from_obj(obj[:pending_exception]),
      )
    end
  end

  FakeExample =
    Struct.new(
      :execution_result,
      :location,
      :description,
      :full_description,
      :metadata,
      :location_rerun_argument,
      :process_id,
      :command_string,
    )

  class FakeExample
    def self.from_obj(obj, process_id:, command_string:)
      obj = obj.symbolize_keys
      metadata = obj[:metadata].symbolize_keys

      metadata[:shared_group_inclusion_backtrace].map! do |frame|
        frame = frame.symbolize_keys
        RSpec::Core::SharedExampleGroupInclusionStackFrame.new(
          frame[:shared_group_name],
          frame[:inclusion_location],
        )
      end

      new(
        FakeExecutionResult.from_obj(obj[:execution_result]),
        obj[:location],
        obj[:description],
        obj[:full_description],
        metadata,
        obj[:location_rerun_argument],
        process_id,
        command_string,
      )
    end

    def notification
      RSpec::Core::Notifications::ExampleNotification.for(self)
    end
  end
end
