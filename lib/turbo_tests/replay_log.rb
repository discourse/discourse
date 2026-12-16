# frozen_string_literal: true

require "active_support/core_ext/object/blank"
require "base64"
require "json"
require "open3"
require "securerandom"
require "shellwords"
require "zlib"

module TurboTests
  class ReplayLog
    EXTENSION_DIRECTORIES = "{plugins/*,themes/*,tmp/themes/*,tmp/component}"
    ENV_KEYS = %w[
      CAPYBARA_DEFAULT_MAX_WAIT_TIME
      CHECKOUT_TIMEOUT
      CI
      DEBUG_PRELOADED_APP_DATA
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
      SKIP_POST_DEPLOYMENT_MIGRATIONS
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

    def self.load(worker_id:, example_id:, data:)
      unless worker_id == "multisite" || worker_id.match?(/\A[1-9]\d*\z/)
        raise ArgumentError, "Invalid replay worker ID: #{worker_id.inspect}."
      end

      log = JSON.parse(Zlib.inflate(Base64.strict_decode64(data)))
      unless log.is_a?(Hash) && log["worker_id"] == worker_id && log["examples"].is_a?(Array) &&
               log["examples"].last == example_id
        raise ArgumentError, "The replay data does not match the worker and example ID."
      end
      check_source(log)
      import_mode = log.fetch("import_mode")
      if import_mode != (ENV["IMPORT"] == "1")
        flag = import_mode ? 1 : 0
        raise ArgumentError, "Replay bundle mode differs. Run the command with IMPORT=#{flag}."
      end
      environment = log.fetch("environment")
      files = log.fetch("files")
      log
        .fetch("extensions")
        .each do |directory, sha|
          if revision(directory) != sha
            raise ArgumentError, "Replay requires #{directory} at revision #{sha}."
          end
        end
      validate_spec_paths(files)

      timeout = environment["CHECKOUT_TIMEOUT"].to_s.strip.presence
      if timeout
        seconds = Float(timeout, exception: false)
        unless seconds&.finite? && seconds >= 0
          raise ArgumentError, "Replay CHECKOUT_TIMEOUT must be a finite nonnegative number."
        end
      end
      environment["CHECKOUT_TIMEOUT"] = timeout

      required_environment = log.fetch("required_environment")
      captures_screenshots = environment["TAKE_SCREENSHOTS"] == "1"
      requires_remote_theme =
        captures_screenshots && required_environment.include?(REMOTE_THEME_URL_KEY) &&
          files.any? { |file| File.identical?(file, "spec/system/theme_screenshots_spec.rb") }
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
      (SERVICE_ENVIRONMENT.fetch("livekit") - required_environment).each { |key| ENV.delete(key) }
      ENV.delete(REMOTE_THEME_URL_KEY) unless requires_remote_theme
      ENV["SCREENSHOTS_DIR"] = "tmp/screenshots-#{SecureRandom.hex}" if captures_screenshots

      {
        seed: log.fetch("seed"),
        selectors: log.fetch("selectors"),
        plugins: log.fetch("plugin_set"),
        worker_id: worker_id,
        files:,
        order: log.fetch("examples"),
        target: example_id,
        setup: log["setup"],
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

    def self.revision(directory)
      return unless File.directory?(directory)

      output, status = Open3.capture2("git", "-C", directory, "rev-parse", "HEAD", err: File::NULL)
      output.strip if status.success?
    end

    def self.source
      commit, status = Open3.capture2("git", "log", "-1", "--pretty=raw", err: File::NULL)
      return {} unless status.success?

      {
        revision: commit[/^commit (\h+)/, 1],
        tree: commit[/^tree (\h+)/, 1],
        parents: commit.scan(/^parent (\h+)/).flatten,
      }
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

    def initialize(seed:, selectors:)
      @seed = seed
      @selectors = selectors
      @import_mode = ENV["IMPORT"] == "1"
      @s3_enabled = ENV["S3_SYSTEM_TEST_ENDPOINT"].present?
      @failures = []
      @workers =
        Hash.new do |workers, worker_id|
          workers[worker_id] = { files: [], examples: [], required_environment: [] }
        end
    end

    def record_setup(worker_id:, digest:, plugins:)
      @workers[worker_id].merge!(setup: digest, plugins:)
    end

    def claim(worker_id:, file:)
      @workers[worker_id][:files] << file
    end

    def example(worker_id:, example_id:, service:, failure:)
      worker = @workers[worker_id]
      worker[:examples] << example_id
      if keys = SERVICE_ENVIRONMENT[service]
        worker[:required_environment] |= keys.select { |key| ENV[key].present? }
      end
      return unless failure

      @failures << [
        failure,
        worker[:files].size,
        worker[:examples].size,
        worker[:required_environment],
      ]
    end

    def report(reporter, verbose:)
      if verbose
        reporter.file_order(seed: @seed, workers: @workers.transform_values { _1[:files] })
      else
        reporter.message("Randomized with seed #{@seed}")
      end

      @failures.each do |example, file_count, example_count, required_environment|
        worker_id = example.process_id
        worker = @workers.fetch(worker_id)
        examples = worker[:examples].take(example_count)
        command =
          failure_command(
            worker_id:,
            files: worker[:files].take(file_count),
            examples:,
            setup: worker[:setup],
            plugins: worker[:plugins],
            required_environment:,
          )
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

    def extension_revisions(files:, plugins:)
      @git_extensions ||=
        Dir.glob("#{EXTENSION_DIRECTORIES}/.git").map { |path| File.dirname(path) }
      @revisions ||= {}
      paths = files.flat_map { |file| [File.expand_path(file), File.realpath(file)] }
      referenced =
        @git_extensions.select do |directory|
          roots = ["#{File.expand_path(directory)}/spec/", "#{File.realpath(directory)}/spec/"]
          paths.any? { |path| path.start_with?(*roots) }
        end
      ((plugins & @git_extensions) | referenced).to_h do |directory|
        [directory, @revisions[directory] ||= self.class.__send__(:revision, directory)]
      end
    end

    def failure_command(worker_id:, files:, examples:, setup:, plugins:, required_environment:)
      self.class.__send__(:validate_spec_paths, files)
      @source ||= self.class.__send__(:source)
      if ENV["TAKE_SCREENSHOTS"] == "1" && ENV[REMOTE_THEME_URL_KEY].present?
        required_environment |= [REMOTE_THEME_URL_KEY]
      end

      data =
        JSON.generate(
          **@source,
          worker_id:,
          files:,
          examples:,
          setup:,
          seed: @seed,
          selectors: @selectors,
          import_mode: @import_mode,
          s3_enabled: @s3_enabled,
          pull_request_ref:
            ENV["GITHUB_REF"]&.match?(%r{\Arefs/pull/\d+/merge\z}) ? ENV["GITHUB_REF"] : nil,
          extensions: extension_revisions(files:, plugins:),
          plugin_set: plugins,
          environment: ENV.to_h.slice(*ENV_KEYS),
          required_environment:,
        )
      parts = Base64.strict_encode64(Zlib.deflate(data, Zlib::BEST_COMPRESSION)).scan(/.{1,8192}/)
      command = Shellwords.join(["bin/turbo_rspec", "--replay", worker_id, examples.last, *parts])
      "IMPORT=#{@import_mode ? 1 : 0} #{command}"
    rescue ArgumentError, Errno::ENOENT
      nil
    end
  end
end
