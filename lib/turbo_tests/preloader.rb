# frozen_string_literal: true

require "fileutils"
require "socket"
require_relative "../turbo_tests"
require_relative "worker"

module TurboTests
  class Preloader
    REDIS_START_TIMEOUT = 5

    def initialize(control, fd_channel)
      @control = control
      @control.close_on_exec = true
      @control.sync = true
      @fd_channel = fd_channel
      @fd_channel.close_on_exec = true
      @write_mutex = Mutex.new
      @waiters = []
    end

    def run
      setup = read_command
      return 1 unless setup

      preload(seed: setup.fetch("seed"), selectors: setup.fetch("selectors"))
      send_message(type: "preloaded")

      while (command = read_command)
        case command.fetch("type")
        when "spawn"
          channel = @fd_channel.recv_io(UNIXSocket)
          begin
            spawn_worker(
              worker_id: command.fetch("worker_id"),
              env: command.fetch("env"),
              multisite: command.fetch("multisite"),
              channel:,
            )
          rescue StandardError => error
            channel.close unless channel.closed?
            send_message(
              type: "spawn_failed",
              worker_id: command.fetch("worker_id"),
              message: error.message,
            )
            return 1
          end
        else
          return 1
        end
      end

      0
    ensure
      @control.close unless @control.closed?
      @fd_channel.close unless @fd_channel.closed?
      @waiters.each(&:join)
    end

    private

    def read_command
      line = @control.gets
      JSON.parse(line) if line
    end

    def send_message(**payload)
      @write_mutex.synchronize { @control.puts(JSON.generate(payload)) unless @control.closed? }
    rescue Errno::EPIPE, Errno::ECONNRESET, IOError
      nil
    end

    def preload(seed:, selectors:)
      @rspec_runner = Worker.configure_rspec(seed:, selectors:)
      prepare_for_fork
    end

    def prepare_for_fork
      if defined?(ActiveRecord::Base)
        ActiveRecord::Base.connection_handler.clear_all_connections!(:all)
      end
      if defined?(Discourse)
        Discourse.before_fork
        Discourse.redis.close if Discourse.redis
      end
      $stdout.flush
      $stderr.flush
    end

    def spawn_worker(worker_id:, env:, multisite:, channel:)
      $stdout.flush
      $stderr.flush

      pid =
        fork do
          Process.setsid
          @control.close
          @fd_channel.close
          $stdin.reopen(File::NULL)
          env.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
          srand
          rebind_child_resources(worker_id:, multisite:) if defined?(Rails)
          worker = TurboTests::Worker.new(channel, preconfigured_runner: @rspec_runner)
          exit(worker.run)
        end

      channel.close
      send_message(type: "spawned", worker_id:, pid:)
      @waiters << Thread.new do
        _, status = Process.waitpid2(pid)
        send_message(
          type: "exited",
          worker_id:,
          exitstatus: status.exitstatus,
          termsig: status.termsig,
        )
      end
    end

    def rebind_child_resources(worker_id:, multisite:)
      if multisite
        ActiveRecord::Base.establish_connection(:test)
      else
        n = worker_id.to_i
        port = start_worker_redis(n)
        ENV["DISCOURSE_REDIS_PORT"] = port.to_s
        ENV["RAILS_DB"] = "discourse_test_#{n}"

        GlobalSetting.load_defaults
        GlobalSetting.reset_redis_config!
        rebind_database("discourse_test_#{n}")
      end

      RailsMultisite::ConnectionManagement.clear_settings!
      rebind_redis_clients

      Demon::DiscourseVips.release_inherited_worker if defined?(Demon::DiscourseVips)
      MessageBus.after_fork if defined?(MessageBus)
      SiteSetting.after_fork if defined?(SiteSetting)
      PrettyText.reset_context if defined?(PrettyText)
      AssetProcessor.reset_context if defined?(AssetProcessor)
    end

    def start_worker_redis(worker_number)
      port = 10_000 + worker_number
      redis_dir = "tmp/test_data_#{worker_number}/redis"
      FileUtils.rm_rf("tmp/test_data_#{worker_number}")
      FileUtils.mkdir_p(redis_dir)

      redis_pid =
        Process.spawn(
          { "LD_PRELOAD" => nil },
          "redis-server",
          "--dir",
          redis_dir,
          "--port",
          port.to_s,
          out: File::NULL,
        )

      at_exit { stop_worker_redis(redis_pid) }

      wait_for_redis(port, redis_pid)
      port
    end

    def stop_worker_redis(redis_pid, timeout_seconds: 2.0)
      Process.kill("SIGTERM", redis_pid)
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + timeout_seconds
      while Process.clock_gettime(Process::CLOCK_MONOTONIC) < deadline
        return if Process.waitpid(redis_pid, Process::WNOHANG)

        sleep 0.02
      end
      Process.kill("SIGKILL", redis_pid)
      Process.waitpid(redis_pid)
    rescue Errno::ESRCH, Errno::ECHILD
      nil
    end

    def wait_for_redis(port, redis_pid, timeout: REDIS_START_TIMEOUT)
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + timeout
      loop do
        if Process.waitpid(redis_pid, Process::WNOHANG)
          raise "Worker redis-server on port #{port} exited prematurely"
        end
        remaining = deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC)
        raise "Timed out waiting for worker redis-server on port #{port}" if remaining <= 0
        begin
          socket = TCPSocket.new("127.0.0.1", port, connect_timeout: remaining)
          begin
            socket.timeout = [deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC), 0.01].max
            socket.write("INFO server\r\n")
            info = read_redis_info(socket, deadline)
          ensure
            socket.close
          end
          return if info&.include?("process_id:#{redis_pid}\r\n")
          raise "Unexpected redis-server listening on port #{port}"
        rescue IO::TimeoutError
          raise "Timed out waiting for worker redis-server on port #{port}"
        rescue Errno::ECONNREFUSED, Errno::EHOSTUNREACH, EOFError, Errno::ECONNRESET
          if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline
            raise "Timed out waiting for worker redis-server on port #{port}"
          end
          sleep 0.01
        end
      end
    end

    def read_redis_info(socket, deadline)
      buffer = +""
      body_offset = nil
      body_length = nil

      loop do
        remaining = deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC)
        raise IO::TimeoutError if remaining <= 0

        ready = IO.select([socket], nil, nil, remaining)
        raise IO::TimeoutError unless ready

        chunk = socket.read_nonblock(4096, exception: false)
        next if chunk == :wait_readable
        raise EOFError if chunk.nil?

        buffer << chunk
        if body_offset.nil? && (crlf = buffer.index("\r\n"))
          header = buffer.byteslice(0, crlf)
          return nil unless header.start_with?("$")

          body_length = header[1..].to_i
          body_offset = crlf + 2
        end

        if body_offset && buffer.bytesize >= body_offset + body_length
          return buffer.byteslice(body_offset, body_length)
        end
      end
    end

    def rebind_database(db_name)
      test_config = ActiveRecord::Base.configurations.configs_for(env_name: "test", name: "primary")
      updated_hash = test_config.configuration_hash.merge(database: db_name)
      updated_configs =
        ActiveRecord::Base.configurations.configurations.map do |cfg|
          if cfg.env_name == "test" && cfg.name == "primary"
            ActiveRecord::DatabaseConfigurations::HashConfig.new(
              cfg.env_name,
              cfg.name,
              updated_hash,
            )
          else
            cfg
          end
        end
      ActiveRecord::Base.configurations = ActiveRecord::DatabaseConfigurations.new(updated_configs)
      ActiveRecord::Base.establish_connection(updated_hash)
    end

    def rebind_redis_clients
      Discourse.redis = DiscourseRedis.new
      $redis = Discourse.redis # rubocop:disable Style/GlobalVars

      if defined?(Logster) && Logster.store.respond_to?(:redis=)
        logster_redis = DiscourseRedis.new
        Logster.store.redis = logster_redis
        if Logster.store.respond_to?(:redis_prefix=)
          Logster.store.redis_prefix = proc { logster_redis.namespace }
        end
        if Logster.store.respond_to?(:redis_raw_connection=)
          Logster.store.redis_raw_connection = logster_redis.without_namespace
        end
      end

      if defined?(Rack::MiniProfiler) &&
           Rack::MiniProfiler.config.storage_instance.is_a?(Rack::MiniProfiler::RedisStore)
        Rack::MiniProfiler.config.storage_instance =
          Rack::MiniProfiler::RedisStore.new(
            connection: DiscourseRedis.new(nil, namespace: false),
            expires_in: ENV["DISCOURSE_MINI_PROFILER_STORAGE_EXPIRY_SECONDS"]&.to_i,
          )
      end

      if defined?(Sidekiq)
        Sidekiq.configure_client { |config| config.redis = Discourse.sidekiq_redis_config }
        if (pool = Sidekiq.default_configuration.instance_variable_get(:@redis))
          pool.shutdown { |conn| conn.close }
          Sidekiq.default_configuration.instance_variable_set(:@redis, nil)
        end
      end

      if defined?(MiniScheduler)
        MiniScheduler.redis = DiscourseRedis.new(Discourse.sidekiq_redis_config)
      end
    end
  end
end
