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
end
