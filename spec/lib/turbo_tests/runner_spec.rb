# frozen_string_literal: true

require "tmpdir"

RSpec.describe TurboTests::Runner do
  it "dispatches files to workers in seeded order regardless of example counts" do
    seed = 42
    files = (1..8).map { |n| "file_#{n}_spec.rb" }
    seeded_files = files.shuffle(random: Random.new(seed))
    telemetry = instance_spy(TurboTests::Telemetry, env: {}, examples_path: nil)
    connection = instance_double(PG::Connection)
    allow(TurboTests::Telemetry).to receive(:from_env).and_return(telemetry)
    allow(ParallelTests).to receive(:determine_number_of_processes).and_return(2)
    allow(PG).to receive(:connect).and_yield(connection)
    allow(connection).to receive(:exec).and_return(
      instance_double(PG::Result, column_values: %w[discourse_test_1 discourse_test_2]),
    )
    claimed_files = []
    allow(telemetry).to receive(:record_claim) do |worker_id, file:|
      claimed_files << file if worker_id != "multisite"
    end

    success =
      Dir.mktmpdir do |directory|
        Dir.chdir(directory) do
          files.each { |file| File.write(file, <<~RUBY) }
              RSpec.describe "#{file}" do
                it("loads every file first", type: :multisite) { File.write("loaded", "") }
                #{file == seeded_files.last ? 20 : 1}.times do |n|
                  it("passes \#{n}") do
                    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
                    until File.exist?("loaded")
                      raise "timed out waiting for multisite load" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
                      sleep 0.01
                    end
                  end
                end
              end
            RUBY

          described_class.new(
            reporter: TurboTests::Reporter.new(start_time: Time.now, max_timings_count: 0),
            files:,
            seed: seed.to_s,
            fail_fast: nil,
            profile: false,
            retry_and_log_flaky_tests: false,
            ordered: false,
          ).run
        end
      end

    expect(success).to eq(true)
    expect(claimed_files).to eq(seeded_files)
  end

  it "passes profiling configuration to the preloader before RSpec configures" do
    files = %w[first_spec.rb second_spec.rb]
    telemetry = instance_spy(TurboTests::Telemetry, env: {}, examples_path: nil)
    connection = instance_double(PG::Connection)
    allow(TurboTests::Telemetry).to receive(:from_env).and_return(telemetry)
    allow(ParallelTests).to receive(:determine_number_of_processes).and_return(2)
    allow(PG).to receive(:connect).and_yield(connection)
    allow(connection).to receive(:exec).and_return(
      instance_double(PG::Result, column_values: %w[discourse_test_1 discourse_test_2]),
    )
    reporter = TurboTests::Reporter.new(start_time: Time.now, max_timings_count: 2)

    success =
      Dir.mktmpdir do |directory|
        Dir.chdir(directory) do
          File.write(".rspec", "--require ./profile_helper\n")
          File.write("profile_helper.rb", <<~RUBY)
            if ENV["DISCOURSE_RSPEC_PROFILE_EACH_EXAMPLE"] == "1"
              RSpec.configure do |config|
                config.around(:each) do |example|
                  example.run
                  example.metadata[:run_duration_ms] = 12.3
                end
              end
            end
          RUBY
          files.each { |file| File.write(file, <<~RUBY) }
              RSpec.describe "#{file}" do
                it("passes") { expect(1).to eq(1) }
              end
            RUBY

          described_class.new(
            reporter:,
            files:,
            seed: "42",
            fail_fast: nil,
            profile: true,
            retry_and_log_flaky_tests: false,
            ordered: false,
          ).run
        end
      end

    expect(success).to eq(true)
    expect(reporter.instance_variable_get(:@timings).size).to eq(2)
  end

  it "times out if a trickling listener occupies the worker redis port" do
    require "turbo_tests/preloader"
    server = TCPServer.new("127.0.0.1", 0)
    port = server.addr[1]
    accepted = []
    accept_thread =
      Thread.new do
        loop do
          client = server.accept
          accepted << client
          Thread.new(client) do |c|
            40.times do
              c.write("x")
              sleep 0.05
            end
          rescue IOError, SystemCallError
            nil
          ensure
            c.close unless c.closed?
          end
        end
      rescue IOError
        nil
      end
    dummy_pid = Process.spawn("sleep", "5")
    control, peer = UNIXSocket.pair
    fd_a, fd_b = UNIXSocket.pair
    preloader = TurboTests::Preloader.new(control, fd_a)

    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    expect { preloader.send(:wait_for_redis, port, dummy_pid, timeout: 0.2) }.to raise_error(
      RuntimeError,
      /Timed out waiting for worker redis-server on port #{port}/,
    )
    expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).to be < 1.0
  ensure
    Process.kill("KILL", dummy_pid) if dummy_pid
    Process.waitpid(dummy_pid) if dummy_pid
    server&.close
    accept_thread&.join(1)
    accepted&.each { |c| c.close unless c.closed? }
    [control, peer, fd_a, fd_b].compact.each { |io| io.close unless io.closed? }
  end
end
