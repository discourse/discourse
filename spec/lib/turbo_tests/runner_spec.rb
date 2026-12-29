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

  describe ".select_shard" do
    it "partitions files into disjoint balanced shards" do
      Dir.mktmpdir do |directory|
        Dir.chdir(directory) do
          files = %w[a_spec.rb b_spec.rb c_spec.rb d_spec.rb e_spec.rb f_spec.rb]
          files.each_with_index { |file, i| File.write(file, "it('x') { visit('/') }\n" * (i + 1)) }

          shards = (1..3).map { |index| described_class.select_shard(files, index:, total: 3) }

          expect(shards.flatten).to contain_exactly(*files)
          expect(shards.map(&:size)).to eq([2, 2, 2])
          weights = shards.map { |shard| shard.sum { |file| described_class.file_weight(file) } }
          expect(weights.max - weights.min).to be < 1.0
        end
      end
    end

    it "normalizes paths, keeps file selectors together, and preserves input order" do
      Dir.mktmpdir do |directory|
        Dir.chdir(directory) do
          File.write("a_spec.rb", "it('a') {}\n")
          File.write("b_spec.rb", "it('b') {}\n" * 4)

          selectors = [
            "./a_spec.rb",
            "b_spec.rb:10",
            File.expand_path("a_spec.rb"),
            "./b_spec.rb[1:1,1:2]",
          ]
          shard_1 = described_class.select_shard(selectors, index: 1, total: 2)
          shard_2 = described_class.select_shard(selectors, index: 2, total: 2)

          expect(shard_1).to eq(%w[b_spec.rb:10 b_spec.rb[1:1,1:2]])
          expect(shard_2).to eq(%w[a_spec.rb])
        end
      end
    end
  end

  it "orders system specs by descending weight and skips the multisite worker when unused" do
    telemetry = instance_spy(TurboTests::Telemetry, env: {}, examples_path: nil)
    connection = instance_double(PG::Connection)
    allow(TurboTests::Telemetry).to receive(:from_env).and_return(telemetry)
    allow(ParallelTests).to receive(:determine_number_of_processes).and_return(1)
    allow(PG).to receive(:connect).and_yield(connection)
    allow(connection).to receive(:exec).and_return(
      instance_double(PG::Result, column_values: %w[discourse_test_1]),
    )
    spawned = []
    claimed_files = []
    allow(telemetry).to receive(:process_spawned) { |worker_id| spawned << worker_id }
    allow(telemetry).to receive(:record_claim) { |_worker_id, file:| claimed_files << file }

    success =
      Dir.mktmpdir do |directory|
        Dir.chdir(directory) do
          FileUtils.mkdir_p("spec/system")
          File.write("spec/system/small_spec.rb", "RSpec.describe('s') { it('a') {} }\n")
          File.write(
            "spec/system/medium_spec.rb",
            "RSpec.describe('m') {\n#{"  it('visit') {}\n" * 4}}\n",
          )
          File.write(
            "spec/system/large_spec.rb",
            "RSpec.describe('l') {\n#{"  it('visit') {}\n" * 10}}\n",
          )

          described_class.new(
            reporter: TurboTests::Reporter.new(start_time: Time.now, max_timings_count: 0),
            files: %w[
              spec/system/small_spec.rb
              spec/system/medium_spec.rb
              spec/system/large_spec.rb
            ],
            seed: "42",
            fail_fast: nil,
            profile: false,
            retry_and_log_flaky_tests: false,
            ordered: false,
          ).run
        end
      end

    expect(success).to eq(true)
    expect(spawned).to eq(["1"])
    expect(claimed_files).to eq(
      %w[spec/system/large_spec.rb spec/system/medium_spec.rb spec/system/small_spec.rb],
    )
  end

  it "creates and removes a temporary DISCOURSE_TEST_STYLESHEET_CACHE_DIR per run" do
    telemetry = instance_spy(TurboTests::Telemetry, env: {}, examples_path: nil)
    connection = instance_double(PG::Connection)
    allow(TurboTests::Telemetry).to receive(:from_env).and_return(telemetry)
    allow(ParallelTests).to receive(:determine_number_of_processes).and_return(1)
    allow(PG).to receive(:connect).and_yield(connection)
    allow(connection).to receive(:exec).and_return(
      instance_double(PG::Result, column_values: %w[discourse_test_1]),
    )
    previous = ENV["DISCOURSE_TEST_STYLESHEET_CACHE_DIR"]
    ENV.delete("DISCOURSE_TEST_STYLESHEET_CACHE_DIR")

    cache_dir = nil
    success =
      Dir.mktmpdir do |directory|
        Dir.chdir(directory) do
          FileUtils.mkdir_p("spec/system")
          File.write("spec/system/cache_dir_spec.rb", <<~RUBY)
            RSpec.describe("cache") do
              it("ok") { File.write("cache_dir", ENV["DISCOURSE_TEST_STYLESHEET_CACHE_DIR"]) }
            end
          RUBY

          result =
            described_class.new(
              reporter: TurboTests::Reporter.new(start_time: Time.now, max_timings_count: 0),
              files: %w[spec/system/cache_dir_spec.rb],
              seed: "42",
              fail_fast: nil,
              profile: false,
              retry_and_log_flaky_tests: false,
              ordered: false,
            ).run
          cache_dir = File.read("cache_dir")
          result
        end
      end

    expect(success).to eq(true)
    expect(cache_dir).to include("discourse-test-css-")
    expect(Dir.exist?(cache_dir)).to eq(false)
  ensure
    ENV["DISCOURSE_TEST_STYLESHEET_CACHE_DIR"] = previous
  end

  it "fails loudly when a regular worker encounters an unscheduled multisite example" do
    telemetry = instance_spy(TurboTests::Telemetry, env: {}, examples_path: nil)
    connection = instance_double(PG::Connection)
    allow(TurboTests::Telemetry).to receive(:from_env).and_return(telemetry)
    allow(ParallelTests).to receive(:determine_number_of_processes).and_return(1)
    allow(PG).to receive(:connect).and_yield(connection)
    allow(connection).to receive(:exec).and_return(
      instance_double(PG::Result, column_values: %w[discourse_test_1]),
    )

    success =
      Dir.mktmpdir do |directory|
        Dir.chdir(directory) do
          FileUtils.mkdir_p("spec/system")
          File.write(
            "spec/system/multisite_spec.rb",
            "RSpec.describe('ms') { it('ok', type: :multisite) {} }\n",
          )

          described_class.new(
            reporter: TurboTests::Reporter.new(start_time: Time.now, max_timings_count: 0),
            files: %w[spec/system/multisite_spec.rb],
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
