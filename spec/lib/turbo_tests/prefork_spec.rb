# frozen_string_literal: true

require "open3"
require "socket"
require "tempfile"
require "tmpdir"

RSpec.describe TurboTests::Prefork do
  describe ".enabled?" do
    around do |example|
      saved = {
        "TURBO_RSPEC_PREFORK" => ENV["TURBO_RSPEC_PREFORK"],
        "COVERAGE" => ENV["COVERAGE"],
        "TEST_ENV_NUMBER" => ENV["TEST_ENV_NUMBER"],
      }
      ENV.delete("TURBO_RSPEC_PREFORK")
      ENV.delete("COVERAGE")
      ENV.delete("TEST_ENV_NUMBER")
      example.run
    ensure
      saved.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
    end

    it "returns false when Rails is already initialized" do
      expect(described_class.enabled?(ordered: false, worker_count: 2)).to eq(false)
    end

    it "returns true when eligible and Rails is not initialized" do
      allow(Rails.application).to receive(:initialized?).and_return(false)

      expect(described_class.enabled?(ordered: false, worker_count: 2)).to eq(true)
    end

    it "returns false for ordered runs, single workers, opt-out env, coverage, or preset TEST_ENV_NUMBER" do
      allow(Rails.application).to receive(:initialized?).and_return(false)

      expect(described_class.enabled?(ordered: true, worker_count: 2)).to eq(false)
      expect(described_class.enabled?(ordered: false, worker_count: 1)).to eq(false)

      ENV["TURBO_RSPEC_PREFORK"] = "0"
      expect(described_class.enabled?(ordered: false, worker_count: 2)).to eq(false)
      ENV.delete("TURBO_RSPEC_PREFORK")

      ENV["COVERAGE"] = ""
      expect(described_class.enabled?(ordered: false, worker_count: 2)).to eq(false)
      ENV.delete("COVERAGE")

      ENV["TEST_ENV_NUMBER"] = "1"
      expect(described_class.enabled?(ordered: false, worker_count: 2)).to eq(false)
    end
  end

  describe ".configure_child!" do
    it "isolates Redis, ActiveRecord, MessageBus, caches, and cleans up redis-server on exit" do
      worker_number = 5_000 + (Process.pid % 10_000)
      expected_port = 10_000 + worker_number
      current_db = ActiveRecord::Base.connection.current_database
      parent_backend_id = MessageBus.backend_instance.object_id
      data_dir = TurboTests::ROOT.join("tmp/test_data_#{worker_number}")
      reader, writer = IO.pipe

      pid =
        Process.fork do
          reader.close
          RSpec::Core::Runner.disable_autorun!
          # Discard inherited PG sockets locally so the parent's transaction stays intact.
          ActiveRecord::Base.connection_handler.connection_pool_list(:all).each(&:discard!)
          # Ensure FileStore::BaseStore is loaded before rebinding so CACHE_DIR update is exercised.
          initial_cache_dir = FileStore::BaseStore::CACHE_DIR

          base_config = Rails.application.config.database_configuration
          ENV["TEST_ENV_NUMBER"] = worker_number.to_s
          allow_config = base_config.deep_dup
          allow_config["test"]["database"] = current_db
          Rails.application.config.define_singleton_method(:database_configuration) { allow_config }

          described_class.configure_child!(test_env_number: worker_number.to_s)

          Discourse.redis.set("prefork_spec_probe", "isolated")
          result = {
            rails_db_env: ENV["RAILS_DB"],
            redis_port_env: ENV["DISCOURSE_REDIS_PORT"],
            global_setting_port: GlobalSetting.redis_port.to_i,
            discourse_redis_port: Discourse.redis.without_namespace.connection[:port],
            global_redis_port: $redis.without_namespace.connection[:port],
            logster_redis_port: Logster.store.redis.without_namespace.connection[:port],
            logster_raw_port: Logster.store.redis_raw_connection.connection[:port],
            sidekiq_redis_port: Sidekiq.redis { |conn| conn.config.port },
            mini_scheduler_port: MiniScheduler.redis.without_namespace.connection[:port],
            rails_cache_port: Rails.cache.redis.without_namespace.connection[:port],
            discourse_cache_port: Discourse.cache.redis.without_namespace.connection[:port],
            probe_value: Discourse.redis.get("prefork_spec_probe"),
            ar_db: ActiveRecord::Base.connection.current_database,
            mini_sql_db: DB.query_single("SELECT current_database()").first,
            multisite_db:
              RailsMultisite::ConnectionManagement.with_connection("default") do
                ActiveRecord::Base.connection.current_database
              end,
            structure_load_flags: ActiveRecord::Tasks::DatabaseTasks.structure_load_flags,
            initial_cache_dir:,
            cache_dir: FileStore::BaseStore::CACHE_DIR,
            message_bus_backend: MessageBus.config[:backend],
            message_bus_backend_id: MessageBus.backend_instance.object_id,
          }

          writer.puts(JSON.generate(result))
          writer.close
          exit(0)
        end

      writer.close
      payload = reader.read
      reader.close
      _, status = Process.waitpid2(pid)

      expect(status.success?).to eq(true)
      result = JSON.parse(payload, symbolize_names: true)

      expect(result).to include(
        rails_db_env: "discourse_test_#{worker_number}",
        redis_port_env: expected_port.to_s,
        global_setting_port: expected_port,
        discourse_redis_port: expected_port,
        global_redis_port: expected_port,
        logster_redis_port: expected_port,
        logster_raw_port: expected_port,
        sidekiq_redis_port: expected_port,
        mini_scheduler_port: expected_port,
        rails_cache_port: expected_port,
        discourse_cache_port: expected_port,
        probe_value: "isolated",
        ar_db: current_db,
        mini_sql_db: current_db,
        multisite_db: current_db,
        structure_load_flags: nil,
        cache_dir: Rails.root.join("tmp/download_cache_test_#{worker_number}/").to_s,
        message_bus_backend: "memory",
      )
      expect(result[:initial_cache_dir]).not_to eq(result[:cache_dir])
      expect(result[:message_bus_backend_id]).not_to eq(parent_backend_id)

      expect { TCPSocket.new("127.0.0.1", expected_port).close }.to raise_error(Errno::ECONNREFUSED)
    ensure
      begin
        Dir.rmdir(data_dir) if data_dir
      rescue Errno::ENOENT, Errno::ENOTEMPTY
      end
    end

    it "stops the spawned redis-server if subsequent child setup raises" do
      worker_number = 7_000 + (Process.pid % 10_000)
      expected_port = 10_000 + worker_number
      data_dir = TurboTests::ROOT.join("tmp/test_data_#{worker_number}")
      reader, writer = IO.pipe

      pid =
        Process.fork do
          reader.close
          RSpec::Core::Runner.disable_autorun!
          ActiveRecord::Base.connection_handler.connection_pool_list(:all).each(&:discard!)
          Rails
            .application
            .config
            .define_singleton_method(:database_configuration) do
              raise RuntimeError, "database config failed"
            end

          begin
            described_class.configure_child!(test_env_number: worker_number.to_s)
            writer.puts("unexpected_success")
          rescue RuntimeError => error
            writer.puts(error.message)
          end
          writer.close
          exit!(0)
        end

      writer.close
      error_message = reader.read.strip
      reader.close
      Process.waitpid2(pid)

      expect(error_message).to eq("database config failed")
      expect { TCPSocket.new("127.0.0.1", expected_port).close }.to raise_error(Errno::ECONNREFUSED)
    ensure
      begin
        Dir.rmdir(data_dir) if data_dir
      rescue Errno::ENOENT, Errno::ENOTEMPTY
      end
    end

    it "clears inherited parallel RAILS_DB and preserves explicit custom RAILS_DB for multisite workers" do
      run_multisite_child =
        lambda do |initial_rails_db:, stub_site_setting_after_fork: false|
          reader, writer = IO.pipe
          pid =
            Process.fork do
              reader.close
              RSpec::Core::Runner.disable_autorun!
              ActiveRecord::Base.connection_handler.connection_pool_list(:all).each(&:discard!)
              ENV["RAILS_DB"] = initial_rails_db
              ENV.delete("TEST_ENV_NUMBER")

              establish_called = false
              if stub_site_setting_after_fork
                SiteSetting.singleton_class.define_method(:after_fork) {}
                ActiveRecord::Base
                  .singleton_class
                  .define_method(:establish_connection) { |*| establish_called = true }
              end

              described_class.configure_child!(test_env_number: nil)

              db_config =
                ActiveRecord::Base.configurations.configs_for(env_name: "test", name: "primary")
              payload = { rails_db_env: ENV["RAILS_DB"], ar_db_config: db_config.database }
              if stub_site_setting_after_fork
                payload[:establish_called] = establish_called
              else
                payload[:ar_db] = ActiveRecord::Base.connection.current_database
              end

              writer.puts(JSON.generate(payload))
              writer.close
              exit!(0)
            rescue StandardError => error
              writer.puts(
                JSON.generate(
                  error: "#{error.class}: #{error.message}\n#{error.backtrace.first(5).join("\n")}",
                ),
              )
              writer.close
              exit!(1)
            end

          writer.close
          raw = reader.read
          reader.close
          _, status = Process.waitpid2(pid)
          [status, JSON.parse(raw, symbolize_names: true)]
        end

      parallel_status, parallel_result =
        run_multisite_child.call(initial_rails_db: "discourse_test_99")
      expect(parallel_status.success?).to eq(true), parallel_result.inspect
      expect(parallel_result).to eq(
        rails_db_env: nil,
        ar_db_config: "discourse_test",
        ar_db: "discourse_test",
      )

      custom_status, custom_result =
        run_multisite_child.call(
          initial_rails_db: "custom_test",
          stub_site_setting_after_fork: true,
        )
      expect(custom_status.success?).to eq(true), custom_result.inspect
      expect(custom_result).to eq(
        rails_db_env: "custom_test",
        ar_db_config: "custom_test",
        establish_called: true,
      )
    end

    it "raises when another redis-server already owns the worker port and keeps its data and dir intact" do
      worker_number = 6_000 + (Process.pid % 10_000)
      expected_port = 10_000 + worker_number
      data_dir = TurboTests::ROOT.join("tmp/test_data_#{worker_number}")
      FileUtils.mkdir_p(data_dir)
      existing_dir = Dir.mktmpdir("existing-", data_dir.to_s)
      marker_file = File.join(existing_dir, "keep.marker")
      File.write(marker_file, "intact")
      existing_pid =
        Process.spawn(
          { "LD_PRELOAD" => nil },
          "redis-server",
          "--dir",
          existing_dir,
          "--port",
          expected_port.to_s,
          in: File::NULL,
          out: File::NULL,
          err: File::NULL,
        )

      TurboTests::WorkerRedis.wait_for_redis!(port: expected_port, pid: existing_pid)

      existing_client = Redis.new(host: "127.0.0.1", port: expected_port, db: 1)
      existing_client.set("preexisting_owner", "keep_me")

      reader, writer = IO.pipe
      child_pid =
        Process.fork do
          reader.close
          RSpec::Core::Runner.disable_autorun!
          ActiveRecord::Base.connection_handler.connection_pool_list(:all).each(&:discard!)
          begin
            described_class.configure_child!(test_env_number: worker_number.to_s)
            writer.puts("unexpected_success")
          rescue RuntimeError => error
            writer.puts(error.message)
          end
          writer.close
          exit!(0)
        end

      writer.close
      error_message = reader.read.strip
      reader.close
      Process.waitpid2(child_pid)

      expect(error_message).to match(/exited before becoming ready|already in use/)
      expect(existing_client.get("preexisting_owner")).to eq("keep_me")
      expect(File.read(marker_file)).to eq("intact")
    ensure
      existing_client&.close
      TurboTests::WorkerRedis.stop(existing_pid) if existing_pid
      FileUtils.rm_rf(existing_dir) if existing_dir
      begin
        Dir.rmdir(data_dir) if data_dir
      rescue Errno::ENOENT, Errno::ENOTEMPTY
      end
    end
  end

  describe TurboTests::WorkerRedis do
    it "escalates to SIGKILL after the grace timeout when the process ignores SIGTERM" do
      reader, writer = IO.pipe
      pid =
        Process.spawn(
          RbConfig.ruby,
          "-e",
          'Signal.trap("TERM", "IGNORE"); STDOUT.puts("ready"); STDOUT.flush; sleep 60',
          in: File::NULL,
          out: writer,
        )
      writer.close
      expect(reader.gets&.strip).to eq("ready")
      reader.close

      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      described_class.stop(pid, grace_seconds: 0.1)
      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

      expect(elapsed).to be < 1.5
      expect { Process.kill(0, pid) }.to raise_error(Errno::ESRCH)
    end

    it "respects the startup deadline when Socket.tcp times out on connect" do
      dummy_pid = Process.spawn(RbConfig.ruby, "-e", "sleep 60", in: File::NULL)
      connect_timeouts = []
      allow(Socket).to receive(:tcp) do |_host, _port, connect_timeout:|
        connect_timeouts << connect_timeout
        sleep 0.02
        raise IO::TimeoutError, "connect timed out"
      end

      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      expect do
        described_class.wait_for_redis!(port: 19_999, pid: dummy_pid, timeout: 0.15)
      end.to raise_error(RuntimeError, /Timed out waiting for redis-server on port 19999/)

      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
      expect(elapsed).to be < 1.5
      expect(connect_timeouts).not_to be_empty
      expect(connect_timeouts).to all(be_between(0, 0.15))
      expect { Process.kill(0, dummy_pid) }.to raise_error(Errno::ESRCH)
    ensure
      described_class.stop(dummy_pid, grace_seconds: 0.1) if dummy_pid
    end

    it "respects the startup deadline against a slow partial TCP listener without hanging" do
      server = TCPServer.new("127.0.0.1", 0)
      port = server.addr[1]
      accepted_sockets = []
      listener =
        Thread.new do
          loop do
            client = server.accept
            accepted_sockets << client
            client.write("$100\r\nprocess_")
          end
        rescue IOError, SystemCallError
          nil
        end

      dummy_pid = Process.spawn(RbConfig.ruby, "-e", "sleep 60", in: File::NULL)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      expect do
        described_class.wait_for_redis!(port:, pid: dummy_pid, timeout: 0.25)
      end.to raise_error(RuntimeError, /Timed out waiting for redis-server on port #{port}/)

      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
      expect(elapsed).to be < 1.5
      expect { Process.kill(0, dummy_pid) }.to raise_error(Errno::ESRCH)
    ensure
      server&.close unless server&.closed?
      accepted_sockets&.each { |client| client.close unless client.closed? }
      listener&.join(1)
      described_class.stop(dummy_pid, grace_seconds: 0.1) if dummy_pid
    end
  end

  describe ".fork_worker" do
    it "does not catch SIGTERM and exits with empty stderr" do
      channel, child_channel = UNIXSocket.pair
      stderr_reader, stderr_writer = IO.pipe
      original_stderr = STDERR.dup

      allow(described_class).to receive(:configure_child!).and_return(nil)
      fake_worker = instance_double(TurboTests::Worker)
      allow(TurboTests::Worker).to receive(:new) do |socket|
        allow(fake_worker).to receive(:run) do
          socket.puts("ready")
          socket.flush
          sleep 60
        end
        fake_worker
      end

      STDERR.reopen(stderr_writer)
      pid =
        described_class.fork_worker(
          worker_id: "1",
          env: {
            "TEST_ENV_NUMBER" => nil,
          },
          channel:,
          child_channel:,
        )
      STDERR.reopen(original_stderr)
      original_stderr.close
      stderr_writer.close
      child_channel.close

      expect(channel.gets&.strip).to eq("ready")
      Process.kill("TERM", pid)
      _, status = Process.waitpid2(pid)
      stderr_output = stderr_reader.read

      expect(status.signaled?).to eq(true)
      expect(status.termsig).to eq(Signal.list["TERM"])
      expect(stderr_output).to eq("")
    ensure
      original_stderr&.close unless original_stderr&.closed?
      stderr_reader&.close unless stderr_reader&.closed?
      stderr_writer&.close unless stderr_writer&.closed?
      channel&.close unless channel&.closed?
      child_channel&.close unless child_channel&.closed?
    end

    it "runs worker at_exit hooks on normal exit and closes passed close_ios" do
      marker_dir = Dir.mktmpdir("prefork-at-exit-")
      worker_marker = File.join(marker_dir, "worker_at_exit_ran")
      extra_file = Tempfile.new("prefork-reporter-out")

      allow(described_class).to receive(:configure_child!).and_return(nil)
      fake_worker = instance_double(TurboTests::Worker)
      allow(TurboTests::Worker).to receive(:new) do |socket|
        allow(fake_worker).to receive(:run) do
          RSpec::Core::Runner.disable_autorun!
          ActiveRecord::Base.connection_handler.connection_pool_list(:all).each(&:discard!)
          at_exit { File.write(worker_marker, "ran") }
          socket.puts(JSON.generate(closed: extra_file.closed?))
          socket.flush
          0
        end
        fake_worker
      end

      channel, child_channel = UNIXSocket.pair
      worker_pid =
        described_class.fork_worker(
          worker_id: "1",
          env: {
            "TEST_ENV_NUMBER" => nil,
          },
          channel:,
          child_channel:,
          close_ios: [extra_file],
        )
      child_channel.close
      worker_report = JSON.parse(channel.gets, symbolize_names: true)
      channel.close
      _, worker_status = Process.waitpid2(worker_pid)

      expect(worker_status.success?).to eq(true)
      expect(worker_report).to eq(closed: true)
      expect(File.read(worker_marker)).to eq("ran")
    ensure
      extra_file&.close!
      FileUtils.rm_rf(marker_dir) if marker_dir
    end
  end

  describe TurboTests::Runner do
    it "skips preboot when prefork is disabled" do
      reporter =
        instance_spy(
          TurboTests::Reporter,
          failed_examples: [],
          examples_ran?: false,
          file_outputs: [],
        )
      allow(TurboTests::Telemetry).to receive(:from_env).and_return(nil)
      allow(TurboTests::Prefork).to receive(:boot_environment!)

      described_class.new(
        reporter:,
        files: [],
        seed: "123",
        fail_fast: nil,
        profile: false,
        retry_and_log_flaky_tests: false,
        ordered: false,
        prefork: false,
      ).run

      expect(TurboTests::Prefork).not_to have_received(:boot_environment!)
    end

    it "reports an infrastructure error and finishes the reporter when preboot raises" do
      reporter = instance_spy(TurboTests::Reporter, failed_examples: [], examples_ran?: false)
      connection = instance_double(PG::Connection)
      allow(TurboTests::Telemetry).to receive(:from_env).and_return(nil)
      allow(ParallelTests).to receive(:determine_number_of_processes).and_return(2)
      allow(PG).to receive(:connect).and_yield(connection)
      allow(connection).to receive(:exec).and_return(
        instance_double(PG::Result, column_values: %w[discourse_test_1 discourse_test_2]),
      )
      allow(TurboTests::Prefork).to receive(:enabled?).and_return(true)
      allow(TurboTests::Prefork).to receive(:boot_environment!).and_raise(
        RuntimeError,
        "boom during boot",
      )

      success =
        described_class.new(
          reporter:,
          files: ["spec/lib/turbo_tests/prefork_spec.rb"],
          seed: "123",
          fail_fast: nil,
          profile: false,
          retry_and_log_flaky_tests: false,
          ordered: false,
        ).run

      expect(success).to eq(false)
      expect(reporter).to have_received(:message).with(/boom during boot/)
      expect(reporter).to have_received(:error_outside_of_examples)
      expect(reporter).to have_received(:finish)
    end

    it "stops already-forked workers if a subsequent fork raises" do
      reporter =
        instance_spy(
          TurboTests::Reporter,
          failed_examples: [],
          examples_ran?: false,
          file_outputs: [],
        )
      connection = instance_double(PG::Connection)
      allow(TurboTests::Telemetry).to receive(:from_env).and_return(nil)
      allow(ParallelTests).to receive(:determine_number_of_processes).and_return(2)
      allow(PG).to receive(:connect).and_yield(connection)
      allow(connection).to receive(:exec).and_return(
        instance_double(PG::Result, column_values: %w[discourse_test_1 discourse_test_2]),
      )
      allow(TurboTests::Prefork).to receive(:enabled?).and_return(true)
      allow(TurboTests::Prefork).to receive(:boot_environment!)
      allow(TurboTests::Prefork).to receive(:prepare_for_fork!)

      first_reader, first_writer = IO.pipe
      fork_calls = 0
      allow(TurboTests::Prefork).to receive(:fork_worker) do |channel:, child_channel:, **|
        fork_calls += 1
        if fork_calls == 1
          Process.fork do
            Process.setsid
            Signal.trap("TERM", "DEFAULT")
            ActiveRecord::Base.connection_handler.connection_pool_list(:all).each(&:discard!)
            channel.close
            child_channel.close
            first_reader.close
            sleep 60
          end
        else
          raise RuntimeError, "unexpected fork failure"
        end
      end

      expect do
        described_class.new(
          reporter:,
          files: ["spec/lib/turbo_tests/prefork_spec.rb"],
          seed: "123",
          fail_fast: nil,
          profile: false,
          retry_and_log_flaky_tests: false,
          ordered: false,
        ).run
      end.to raise_error(RuntimeError, "unexpected fork failure")

      first_writer.close
      expect(IO.select([first_reader], nil, nil, 1)).not_to be_nil
      expect(first_reader.read).to eq("")
    ensure
      first_reader&.close unless first_reader&.closed?
      first_writer&.close unless first_writer&.closed?
    end
  end

  describe TurboTests::ProcessSession do
    it "stops an attached forked worker and its child processes" do
      reader, writer = IO.pipe
      grandchild_reader, grandchild_writer = IO.pipe

      pid =
        Process.fork do
          Process.setsid
          Signal.trap("TERM", "DEFAULT")
          ActiveRecord::Base.connection_handler.connection_pool_list(:all).each(&:discard!)
          reader.close
          grandchild_reader.close
          grandchild_pid =
            Process.spawn(
              RbConfig.ruby,
              "-e",
              "sleep 60",
              :in => File::NULL,
              grandchild_writer.fileno => grandchild_writer,
            )
          grandchild_writer.close
          writer.puts(grandchild_pid)
          writer.close
          sleep 60
        end

      writer.close
      grandchild_writer.close
      reader.gets
      reader.close

      session = described_class.attach(pid)
      expect(session.running?).to eq(true)
      expect(IO.select([grandchild_reader], nil, nil, 0)).to be_nil
      expect(session.stop).to eq(true)
      expect(session.running?).to eq(false)
      expect(IO.select([grandchild_reader], nil, nil, 1)).not_to be_nil
      expect(grandchild_reader.read).to eq("")
    ensure
      grandchild_reader&.close unless grandchild_reader&.closed?
    end
  end

  describe "bin/turbo_rspec prefork subprocess integration" do
    def parallel_databases_present?
      databases =
        PG.connect(dbname: "discourse_test") do |connection|
          connection.exec("SELECT datname FROM pg_database WHERE datallowconn").column_values(0)
        end
      databases.include?("discourse_test_1") && databases.include?("discourse_test_2")
    rescue PG::Error
      false
    end

    def clean_subprocess_env
      {
        "RAILS_ENV" => "test",
        "LOAD_PLUGINS" => "0",
        "PARALLEL_TEST_PROCESSORS" => "2",
        "TURBO_RSPEC_PREFORK" => "1",
        "TEST_ENV_NUMBER" => nil,
        "RAILS_DB" => nil,
        "DISCOURSE_REDIS_PORT" => nil,
        "DISCOURSE_TURBO_RSPEC_RETRY_AND_LOG_FLAKY_TESTS" => nil,
        "DISCOURSE_TEST_TELEMETRY" => nil,
        "COVERAGE" => nil,
      }
    end

    it "preboots Rails in parent, isolates worker DBs and Redis, disables prefork for -r, and cleans up after exit and crash" do
      if Discourse.is_parallel_test?
        skip "Cannot nest parallel bin/turbo_rspec inside an active parallel worker"
      end
      unless parallel_databases_present?
        skip "Requires discourse_test_1 and discourse_test_2 databases"
      end

      Dir.mktmpdir("prefork-e2e-", TurboTests::ROOT.join("tmp")) do |dir|
        log_path = File.join(dir, "workers.jsonl")
        spec_a = File.join(dir, "worker_a_spec.rb")
        spec_b = File.join(dir, "worker_b_spec.rb")

        [[spec_a, "a", "b"], [spec_b, "b", "a"]].each do |path, own_tag, peer_tag|
          File.write(path, <<~RUBY)
            # frozen_string_literal: true

            RSpec.describe "prefork worker #{own_tag}" do
              it "runs regular example in isolated DB and Redis" do
                File.write("#{dir}/started_#{own_tag}", "")
                deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
                until File.exist?("#{dir}/started_#{peer_tag}")
                  break if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline
                  sleep 0.01
                end

                File.open("#{log_path}", "a") do |file|
                  file.flock(File::LOCK_EX)
                  file.puts(
                    JSON.generate(
                      role: "regular",
                      pid: Process.pid,
                      ppid: Process.ppid,
                      boot_pid: DiscourseLogstashLogger::PROCESS_PID,
                      rails_initialized: defined?(Rails) && Rails.application&.initialized?,
                      test_env_number: ENV["TEST_ENV_NUMBER"],
                      database: ActiveRecord::Base.connection.current_database,
                      redis_port: Discourse.redis.without_namespace.connection[:port],
                      redis_pid: Discourse.redis.without_namespace.info["process_id"].to_i,
                    ),
                  )
                end
              end

              it "runs multisite example on discourse_test", type: :multisite do
                File.open("#{log_path}", "a") do |file|
                  file.flock(File::LOCK_EX)
                  file.puts(
                    JSON.generate(
                      role: "multisite",
                      pid: Process.pid,
                      ppid: Process.ppid,
                      boot_pid: DiscourseLogstashLogger::PROCESS_PID,
                      rails_initialized: defined?(Rails) && Rails.application&.initialized?,
                      test_env_number: ENV["TEST_ENV_NUMBER"],
                      database: ActiveRecord::Base.connection.current_database,
                    ),
                  )
                end
              end
            end
          RUBY
        end

        stdout, stderr, status =
          Open3.capture3(
            clean_subprocess_env,
            TurboTests::ROOT.join("bin/turbo_rspec").to_s,
            "--seed",
            "12345",
            spec_a,
            spec_b,
            chdir: TurboTests::ROOT.to_s,
          )

        expect(status.success?).to eq(true), "stdout:\n#{stdout}\nstderr:\n#{stderr}"

        rows = File.readlines(log_path).map { |line| JSON.parse(line, symbolize_names: true) }
        regular_rows = rows.select { |row| row[:role] == "regular" }
        multisite_rows = rows.select { |row| row[:role] == "multisite" }

        # Every worker inherits the parent's prebooted Rails environment rather than cold booting.
        expect(rows.map { |row| row[:rails_initialized] }.uniq).to eq([true])
        expect(rows.map { |row| row[:boot_pid] }.uniq.size).to eq(1)
        rows.each do |row|
          expect(row[:boot_pid]).to eq(row[:ppid])
          expect(row[:boot_pid]).not_to eq(row[:pid])
        end

        expect(regular_rows.map { |row| row[:database] }).to contain_exactly(
          "discourse_test_1",
          "discourse_test_2",
        )
        expect(regular_rows.map { |row| row[:redis_port] }).to contain_exactly(10_001, 10_002)
        expect(regular_rows.map { |row| row[:redis_pid] }.uniq.size).to eq(2)
        expect(multisite_rows).not_to be_empty
        expect(multisite_rows.map { |row| row[:database] }.uniq).to eq(["discourse_test"])
        expect(multisite_rows.map { |row| row[:test_env_number] }.uniq).to eq([nil])

        [10_001, 10_002].each do |port|
          expect { TCPSocket.new("127.0.0.1", port).close }.to raise_error(Errno::ECONNREFUSED)
        end

        # Passing -r disables prefork so custom parent requires and their at_exit hooks run only once.
        require_log = File.join(dir, "require_at_exit.log")
        custom_require = File.join(dir, "custom_require.rb")
        File.write(custom_require, <<~RUBY)
          # frozen_string_literal: true
          at_exit { File.write("#{require_log}", "\#{Process.pid}\\n", mode: "a") }
        RUBY
        File.delete(log_path)
        FileUtils.rm_f([File.join(dir, "started_a"), File.join(dir, "started_b")])

        req_out, req_err, req_status =
          Open3.capture3(
            clean_subprocess_env,
            TurboTests::ROOT.join("bin/turbo_rspec").to_s,
            "-r",
            custom_require,
            "--seed",
            "12345",
            spec_a,
            spec_b,
            chdir: TurboTests::ROOT.to_s,
          )

        expect(req_status.success?).to eq(true), "stdout:\n#{req_out}\nstderr:\n#{req_err}"
        expect(File.readlines(require_log).size).to eq(1)
        cold_rows = File.readlines(log_path).map { |line| JSON.parse(line, symbolize_names: true) }
        cold_rows.each { |row| expect(row[:boot_pid]).to eq(row[:pid]) }

        crash_spec = File.join(dir, "crash_spec.rb")
        File.write(crash_spec, <<~RUBY)
          # frozen_string_literal: true

          RSpec.describe "prefork worker crash" do
            it("crashes hard") { Process.kill("KILL", Process.pid) }
          end
        RUBY

        _crash_out, _crash_err, crash_status =
          Open3.capture3(
            clean_subprocess_env,
            TurboTests::ROOT.join("bin/turbo_rspec").to_s,
            "--seed",
            "12345",
            crash_spec,
            chdir: TurboTests::ROOT.to_s,
          )

        expect(crash_status.success?).to eq(false)
        [10_001, 10_002].each do |port|
          expect { TCPSocket.new("127.0.0.1", port).close }.to raise_error(Errno::ECONNREFUSED)
        end
      end
    end
  end
end
