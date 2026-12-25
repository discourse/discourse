# frozen_string_literal: true

require "tmpdir"

RSpec.describe TurboTests::Runner do
  let(:telemetry) { instance_spy(TurboTests::Telemetry, env: {}, examples_path: nil) }

  before do
    connection = instance_double(PG::Connection)
    allow(TurboTests::Telemetry).to receive(:from_env).and_return(telemetry)
    allow(ParallelTests).to receive(:determine_number_of_processes).and_return(2)
    allow(PG).to receive(:connect).and_yield(connection)
    allow(connection).to receive(:exec).and_return(
      instance_double(PG::Result, column_values: %w[discourse_test_1 discourse_test_2]),
    )
  end

  it "dispatches files to workers in seeded order regardless of example counts" do
    seed = 42
    files = (1..8).map { |n| "file_#{n}_spec.rb" }
    seeded_files = files.shuffle(random: Random.new(seed))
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

  it "skips the multisite worker when no spec file references multisite" do
    spawned_workers = []
    allow(telemetry).to receive(:process_spawned) { |worker_id| spawned_workers << worker_id }

    success =
      Dir.mktmpdir do |directory|
        Dir.chdir(directory) do
          File.write("plain_spec.rb", <<~RUBY)
            RSpec.describe "plain" do
              it("passes") { expect(1).to eq(1) }
            end
          RUBY

          described_class.new(
            reporter: TurboTests::Reporter.new(start_time: Time.now, max_timings_count: 0),
            files: ["plain_spec.rb"],
            seed: "42",
            fail_fast: nil,
            profile: false,
            retry_and_log_flaky_tests: false,
            ordered: false,
          ).run
        end
      end

    expect(success).to eq(true)
    expect(spawned_workers).to eq(["1"])
  end

  it "fails when a spec file defines a multisite example without referencing multisite" do
    success =
      Dir.mktmpdir do |directory|
        Dir.chdir(directory) do
          File.write("shared_helper.rb", <<~RUBY)
            RSpec.shared_examples "hidden" do
              it("runs on a second db", type: :multisite) { expect(1).to eq(1) }
            end
          RUBY
          File.write("hidden_spec.rb", <<~RUBY)
            require_relative "shared_helper"
            RSpec.describe "hidden" do
              include_examples "hidden"
            end
          RUBY

          described_class.new(
            reporter: TurboTests::Reporter.new(start_time: Time.now, max_timings_count: 0),
            files: ["hidden_spec.rb"],
            seed: "42",
            fail_fast: nil,
            profile: false,
            retry_and_log_flaky_tests: false,
            ordered: false,
          ).run
        end
      end

    expect(success).to eq(false)
  end
end
