# frozen_string_literal: true

require "active_support/core_ext/object/blank"
require "fileutils"
require "json"
require "open3"
require "securerandom"
require "shellwords"
require "tmpdir"

module TurboTests
  class ReplayLog
    DIRECTORY = "tmp/turbo-rspec-replays"
    EXTENSION_DIRECTORIES = "{plugins/*,themes/*,tmp/themes/*,tmp/component}"
    ENV_KEYS = %w[
      CAPYBARA_DEFAULT_MAX_WAIT_TIME
      CHECKOUT_TIMEOUT
      CI
      DEBUG_PRELOADED_APP_DATA
      DISCOURSE_SYSTEM_TEST_UNTHROTTLED_FRAMES
      EMBER_RAISE_ON_DEPRECATION
      ENABLE_GIFS
      LOAD_PLUGINS
      PREFABRICATION
      RAILS_ENABLE_TEST_LOG
      RAILS_TEST_LOG_LEVEL
      RUBY_YJIT_ENABLE
      SCREENSHOTS_DEVICES
      SCREENSHOTS_MODES
      SCREENSHOTS_SUBSET
      SCREENSHOTS_THEMES
      TAKE_SCREENSHOTS
    ].freeze
    SERVICE_ENVIRONMENT = {
      "s3" => %w[
        S3_SYSTEM_TEST_ACCESS_KEY_ID
        S3_SYSTEM_TEST_BUCKET
        S3_SYSTEM_TEST_ENDPOINT
        S3_SYSTEM_TEST_SECRET_ACCESS_KEY
      ],
      "livekit" => %w[LIVE_LIVEKIT_TEST_URL LIVE_LIVEKIT_TEST_KEY LIVE_LIVEKIT_TEST_SECRET],
    }.freeze
    REMOTE_THEME_URL_KEY = "SCREENSHOTS_THEME_URL"
    private_constant :EXTENSION_DIRECTORIES, :ENV_KEYS, :SERVICE_ENVIRONMENT, :REMOTE_THEME_URL_KEY

    def self.load(path:, worker_id:, example_id:)
      unless worker_id == "multisite" || worker_id.match?(/\A[1-9]\d*\z/)
        raise ArgumentError, "Invalid replay worker ID: #{worker_id.inspect}."
      end

      log = JSON.parse(File.read(path))
      worker = log.fetch("workers").fetch(worker_id)
      failure = worker.fetch("failures").fetch(example_id)
      check_source(log)
      import_mode = log["import_mode"]
      if !import_mode.nil? && import_mode != (ENV["IMPORT"] == "1")
        flag = import_mode == true ? 1 : 0
        raise ArgumentError, "Replay bundle mode differs. Run the command with IMPORT=#{flag}."
      end
      log
        .fetch("extensions")
        .each do |directory, sha|
          if revision(directory) != sha
            raise ArgumentError, "Replay requires #{directory} at revision #{sha}."
          end
        end

      environment = log.fetch("environment")
      timeout = environment["CHECKOUT_TIMEOUT"]
      timeout = timeout.strip.presence if timeout.is_a?(String)
      unless timeout.nil?
        valid_timeout =
          timeout.is_a?(String) &&
            timeout.match?(/\A\+?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?\z/) &&
            Float(timeout, exception: false)&.finite?
        unless valid_timeout
          raise ArgumentError, "Replay CHECKOUT_TIMEOUT must be a finite nonnegative number."
        end
      end
      environment["CHECKOUT_TIMEOUT"] = timeout

      steps = worker.fetch("steps").take(failure)
      validate_spec_paths(steps.map { |step| step.fetch("file") })
      required_environment =
        log.fetch("required_environment", []) |
          steps.flat_map { |step| step.fetch("required_environment", []) }
      captures_screenshots = environment["TAKE_SCREENSHOTS"] == "1"
      requires_remote_theme =
        captures_screenshots && required_environment.include?(REMOTE_THEME_URL_KEY) &&
          steps.any? do |step|
            step["type"] == "example" &&
              File.identical?(
                File.expand_path(step.fetch("file")),
                "spec/system/theme_screenshots_spec.rb",
              )
          end
      required_environment &= SERVICE_ENVIRONMENT.values.flatten
      disabled_s3_variables = log["s3_enabled"] == false ? SERVICE_ENVIRONMENT.fetch("s3") : []
      required_environment -= disabled_s3_variables
      required_environment << REMOTE_THEME_URL_KEY if requires_remote_theme
      missing = required_environment.reject { |key| ENV[key].present? }
      if missing.any?
        raise ArgumentError,
              "Configure the test environment before replay. Missing: #{missing.join(", ")}."
      end
      ENV_KEYS.each { |key| ENV[key] = environment[key] }
      disabled_s3_variables.each { |key| ENV.delete(key) }
      ENV.delete(REMOTE_THEME_URL_KEY) unless requires_remote_theme
      if captures_screenshots
        FileUtils.mkdir_p(DIRECTORY)
        ENV["SCREENSHOTS_DIR"] = Dir.mktmpdir("screenshots-", DIRECTORY)
      end

      {
        seed: log.fetch("seed"),
        selectors: log.fetch("selectors"),
        worker_id: worker_id,
        steps: steps.map { |step| step.transform_keys(&:to_sym) },
        target: example_id,
      }
    rescue Errno::ENOENT, JSON::ParserError, KeyError => error
      raise ArgumentError, "Cannot read replay #{path}: #{error.message}"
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

    def self.revision(directory)
      return unless File.directory?(directory)

      output, status = Open3.capture2("git", "-C", directory, "rev-parse", "HEAD", err: File::NULL)
      output.strip if status.success?
    end

    def self.source
      revision = revision(".")
      return {} unless revision

      output, status = Open3.capture2("git", "cat-file", "-p", revision, err: File::NULL)
      return { revision: revision } unless status.success?

      headers = output.split("\n\n", 2).first.lines
      tree = headers.find { |line| line.start_with?("tree ") }&.delete_prefix("tree ")&.strip
      parents =
        headers.filter_map do |line|
          line.delete_prefix("parent ").strip if line.start_with?("parent ")
        end
      { revision: revision, tree: tree, parents: parents }
    end

    def self.check_source(log)
      current = source
      return if log.fetch("revision", nil) == current[:revision]
      return if log["tree"] && log["tree"] == current[:tree]

      message = "Replay requires Discourse revision #{log.fetch("revision")}."
      if log["pull_request_ref"]
        message += " Fetch #{log.fetch("pull_request_ref")} to obtain the CI checkout."
      end
      if log.fetch("parents", []).size == 2
        message +=
          " If that ref advanced, merge #{log["parents"][1]} into #{log["parents"][0]} and verify tree #{log["tree"]}."
      end
      raise ArgumentError, message
    end

    private_class_method :validate_spec_paths, :revision, :source, :check_source

    attr_reader :path

    def initialize(seed:, selectors:)
      @seed = seed
      @selectors = selectors
      @import_mode = ENV["IMPORT"] == "1"
      @s3_enabled = ENV["S3_SYSTEM_TEST_ENDPOINT"].present?
      @path = File.join(DIRECTORY, "#{SecureRandom.hex(8)}.json")
      @workers = Hash.new { |workers, worker_id| workers[worker_id] = { steps: [], failures: {} } }
    end

    def record(worker_id:, assignment:)
      @workers[worker_id][:steps] << assignment
    end

    def record_service_environment(worker_id:, service:)
      return unless keys = SERVICE_ENVIRONMENT[service]

      steps = @workers[worker_id][:steps]
      steps[-1] = steps.last.merge(required_environment: keys.select { |key| ENV[key].present? })
    end

    def failure_command(worker_id:, example_id:)
      worker = @workers[worker_id]
      self.class.__send__(:validate_spec_paths, worker[:steps].map { |step| step.fetch(:file) })
      worker[:failures][example_id] = worker[:steps].size
      command = Shellwords.join(["bin/turbo_rspec", "--replay", path, worker_id.to_s, example_id])
      "IMPORT=#{@import_mode ? 1 : 0} #{command}"
    rescue ArgumentError, Errno::ENOENT
      nil
    end

    def write
      failed_workers = @workers.select { |_, worker| worker[:failures].any? }
      return if failed_workers.empty?

      FileUtils.mkdir_p(DIRECTORY)
      extensions =
        Dir
          .glob("#{EXTENSION_DIRECTORIES}/.git")
          .to_h do |git_directory|
            directory = File.dirname(git_directory)
            [directory, self.class.__send__(:revision, directory)]
          end

      required_environment =
        (
          if ENV["TAKE_SCREENSHOTS"] == "1" && ENV[REMOTE_THEME_URL_KEY].present?
            [REMOTE_THEME_URL_KEY]
          else
            []
          end
        )

      File.write(
        path,
        JSON.generate(
          **self.class.__send__(:source),
          seed: @seed,
          selectors: @selectors,
          import_mode: @import_mode,
          s3_enabled: @s3_enabled,
          pull_request_ref:
            ENV["GITHUB_REF"]&.match?(%r{\Arefs/pull/\d+/merge\z}) ? ENV["GITHUB_REF"] : nil,
          extensions: extensions,
          environment: ENV.to_h.slice(*ENV_KEYS),
          required_environment:,
          workers: failed_workers,
        ),
      )
    end
  end
end
