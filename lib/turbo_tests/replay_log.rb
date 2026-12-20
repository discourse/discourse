# frozen_string_literal: true

require "base64"
require "json"
require "shellwords"
require "zlib"

module TurboTests
  class ReplayLog
    EXTENSION_DIRECTORIES = "{plugins/*,themes/*,tmp/themes/*,tmp/component}"
    private_constant :EXTENSION_DIRECTORIES

    def self.load(worker_id:, example_id:, data:)
      unless worker_id == "multisite" || worker_id.match?(/\A[1-9]\d*\z/)
        raise ArgumentError, "Invalid replay worker ID: #{worker_id.inspect}."
      end

      log = JSON.parse(Zlib.inflate(Base64.strict_decode64(data)))
      unless log.is_a?(Hash) && log["worker_id"] == worker_id && log["examples"].is_a?(Array) &&
               log["examples"].last == example_id
        raise ArgumentError, "The replay data does not match the worker and example ID."
      end
      files = log.fetch("files")
      validate_spec_paths(files)

      {
        seed: log.fetch("seed"),
        selectors: log.fetch("selectors"),
        worker_id: worker_id,
        files:,
        order: log.fetch("examples"),
        target: example_id,
      }
    rescue Errno::ENOENT, JSON::ParserError, KeyError, Zlib::Error, TypeError => error
      raise ArgumentError, "Cannot read replay: #{error.message}"
    end

    def self.validate_spec_paths(files)
      roots = ["#{File.realpath(".")}/spec/"]
      Dir
        .glob(EXTENSION_DIRECTORIES)
        .each do |extension|
          roots << "#{File.realpath(extension)}/spec/" if File.directory?(extension)
        end

      files.uniq.each do |file|
        path = File.realpath(File.expand_path(file))
        unless path.start_with?(*roots) && path.end_with?("_spec.rb") && File.file?(path)
          raise ArgumentError,
                "Replay step must reference a spec under a core, plugin, or theme spec directory: #{file.inspect}."
        end
      end
    end

    private_class_method :validate_spec_paths

    def initialize(seed:, selectors:)
      @seed = seed
      @selectors = selectors
      @failures = []
      @workers = Hash.new { |workers, worker_id| workers[worker_id] = { files: [], examples: [] } }
    end

    def claim(worker_id:, file:)
      @workers[worker_id][:files] << file
    end

    def example(worker_id:, example_id:, failure:)
      worker = @workers[worker_id]
      worker[:examples] << example_id
      @failures << [failure, worker[:files].size, worker[:examples].size] if failure
    end

    def report(reporter, verbose:)
      if verbose
        reporter.file_order(seed: @seed, workers: @workers.transform_values { _1[:files] })
      else
        reporter.message("Randomized with seed #{@seed}")
      end

      @failures.each do |example, file_count, example_count|
        worker_id = example.process_id
        worker = @workers.fetch(worker_id)
        examples = worker[:examples].take(example_count)
        command = failure_command(worker_id:, files: worker[:files].take(file_count), examples:)
        if command
          reporter.message("Replay: #{command}")
        else
          command = Shellwords.join(["bin/rspec", "--seed", @seed, "--", examples.last])
          reporter.message("Rerun: #{command}")
        end
        example.command_string = command
      end
    end

    private

    def failure_command(worker_id:, files:, examples:)
      self.class.__send__(:validate_spec_paths, files)
      data = JSON.generate(worker_id:, files:, examples:, seed: @seed, selectors: @selectors)
      parts = Base64.strict_encode64(Zlib.deflate(data, Zlib::BEST_COMPRESSION)).scan(/.{1,8192}/)
      Shellwords.join(["bin/turbo_rspec", "--replay", worker_id, examples.last, *parts])
    rescue ArgumentError, Errno::ENOENT
      nil
    end
  end
end
