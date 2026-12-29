# frozen_string_literal: true

require_relative "worker_redis"

module TurboTests
  module Prefork
    class << self
      def enabled?(ordered:, worker_count:)
        return false if ordered || worker_count <= 1
        return false if ENV["TURBO_RSPEC_PREFORK"] == "0"
        return false unless ENV["COVERAGE"].nil?
        return false unless ENV["TEST_ENV_NUMBER"].nil?
        return false unless Process.respond_to?(:fork)
        return false if defined?(Rails) && Rails.application&.initialized?

        true
      end

      def boot_environment!
        ENV["RAILS_ENV"] ||= "test"
        ENV["RACK_ENV"] ||= "test"
        ENV["ENABLE_LOGSTASH_LOGGER"] ||= "1"

        # RspecErrorTracker must be defined before config/environments/test.rb runs
        # so the middleware is inserted into the Rails middleware stack.
        require TurboTests::ROOT.join("spec/support/server_error_tracking").to_s
        require TurboTests::ROOT.join("config/environment").to_s
        require_relative "worker"
      end

      def prepare_for_fork!
        Discourse.before_fork
        ActiveRecord::Base.connection_handler.clear_all_connections!(:all)
        close_redis_connections!
        STDOUT.flush
        STDERR.flush
      end

      def fork_worker(worker_id:, env:, channel:, child_channel:, close_ios: [])
        Process.fork do
          Process.setsid
          %w[INT TERM].each { |signal| Signal.trap(signal, "DEFAULT") }

          channel.close
          close_ios.each { |io| io.close unless io.closed? }
          STDIN.reopen(File::NULL)

          # Reset parent reporter TTY/color overrides (e.g. GITHUB_ACTIONS) before Worker configures RSpec.
          RSpec.configuration.tty = nil
          RSpec.configuration.color_mode = :automatic

          status = run_forked_worker(worker_id:, env:, child_channel:)
          exit(status)
        end
      end

      def configure_child!(test_env_number:)
        redis = nil

        if test_env_number
          n = test_env_number.empty? ? 1 : test_env_number.to_i
          redis = WorkerRedis.start(n:)

          begin
            ENV["DISCOURSE_REDIS_PORT"] = redis.port.to_s
            ENV["RAILS_DB"] = "discourse_test_#{n}"

            rebind_redis!
            rebind_database!(clear_structure_load_flags: true)
            reset_test_cache_dir!
            reset_message_bus!
            Discourse.after_fork
          rescue Exception
            redis.stop
            raise
          end
        else
          ENV.delete("RAILS_DB") if ENV["RAILS_DB"]&.match?(/\Adiscourse_test_\d+\z/)
          rebind_database!(clear_structure_load_flags: false)
          reset_message_bus!
          Discourse.after_fork
        end

        redis
      end

      private

      def run_forked_worker(worker_id:, env:, child_channel:)
        begin
          apply_env!(env)
          configure_child!(test_env_number: env["TEST_ENV_NUMBER"])
        rescue StandardError, ScriptError => error
          warn(
            "RSpec worker #{worker_id} failed before starting: " \
              "#{error.class}: #{error.message}\n#{error.backtrace.join("\n")}",
          )
          return 1
        end

        TurboTests::Worker.new(child_channel).run
      ensure
        STDOUT.flush
        STDERR.flush
      end

      def close_redis_connections!
        Discourse.redis&.reconnect
        if defined?(Logster) && Logster.store.respond_to?(:redis) && Logster.store.redis
          Logster.store.redis.reconnect
        end
        if defined?(MiniScheduler) && MiniScheduler.redis.respond_to?(:reconnect)
          MiniScheduler.redis.reconnect
        end
        if defined?(Sidekiq)
          pool = Sidekiq.default_configuration.instance_variable_get(:@redis)
          pool&.reload(&:close)
        end
      end

      def apply_env!(env)
        env.each do |key, value|
          if value.nil?
            ENV.delete(key)
          else
            ENV[key] = value
          end
        end
      end

      def rebind_redis!
        GlobalSetting.reset_redis_config!

        Discourse.redis = DiscourseRedis.new
        $redis = Discourse.redis # rubocop:disable Style/GlobalVars

        if defined?(Logster) && Logster.store.is_a?(Logster::RedisStore)
          logster_redis = DiscourseRedis.new
          Logster.store.redis = logster_redis
          Logster.store.redis_prefix = Proc.new { logster_redis.namespace }
          Logster.store.redis_raw_connection = logster_redis.without_namespace
        end

        if defined?(Sidekiq)
          Sidekiq.default_configuration.instance_variable_set(:@redis, nil)
          Sidekiq.configure_client { |config| config.redis = Discourse.sidekiq_redis_config }
        end

        if defined?(MiniScheduler)
          MiniScheduler.configure do |config|
            config.redis = DiscourseRedis.new(Discourse.sidekiq_redis_config)
          end
        end
      end

      def reset_message_bus!
        return unless defined?(MessageBus) && MessageBus.config[:backend] == :memory

        # Delete the memoized backend_instance so the child builds a fresh memory backend
        # without inheriting the parent's dead subscriber listener queue.
        MessageBus.config.delete(:backend_instance)
        MessageBus.backend_instance.max_backlog_size = GlobalSetting.message_bus_max_backlog_size
        MessageBus.backend_instance.clear_every = GlobalSetting.message_bus_clear_every
      end

      def rebind_database!(clear_structure_load_flags:)
        ActiveRecord::Tasks::DatabaseTasks.structure_load_flags = nil if clear_structure_load_flags
        ActiveRecord::Base.connection_handler.clear_all_connections!(:all)
        ActiveRecord::Base.configurations = Rails.application.config.database_configuration
        RailsMultisite::ConnectionManagement.clear_settings!
        ActiveRecord::Base.establish_connection
      end

      def reset_test_cache_dir!
        return unless defined?(FileStore::BaseStore)

        # FileStore::BaseStore::CACHE_DIR captures Discourse.test_env_number at load time.
        cache_dir = Rails.root.join("tmp/download_cache_test_#{Discourse.test_env_number}/").to_s
        FileStore::BaseStore.send(:remove_const, :CACHE_DIR)
        FileStore::BaseStore.const_set(:CACHE_DIR, cache_dir)
      end
    end
  end
end
