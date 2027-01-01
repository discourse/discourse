# frozen_string_literal: true

require "tmpdir"

RSpec.describe TurboTests::Runner do
  def spec_content(name:, size_bytes:)
    body = "RSpec.describe(#{name.inspect}) { it(\"passes\") {} }\n"
    remaining = size_bytes - body.bytesize
    remaining > 2 ? "#{body}# #{"x" * (remaining - 3)}\n" : body
  end

  def run_in_tmpdir(files:, written_files:, seed: 42, ordered: false, processes: 1)
    telemetry = instance_spy(TurboTests::Telemetry, env: {}, examples_path: nil)
    allow(TurboTests::Telemetry).to receive(:from_env).and_return(telemetry)

    unless ordered
      connection = instance_double(PG::Connection)
      databases = (1..processes).map { |number| "discourse_test_#{number}" }
      allow(ParallelTests).to receive(:determine_number_of_processes).and_return(processes)
      allow(PG).to receive(:connect).and_yield(connection)
      allow(connection).to receive(:exec).and_return(
        instance_double(PG::Result, column_values: databases),
      )
    end

    claimed_files = []
    allow(telemetry).to receive(:record_claim) do |worker_id, file:|
      claimed_files << file if worker_id != "multisite"
    end

    success =
      Dir.mktmpdir do |directory|
        Dir.chdir(directory) do
          written_files.each do |file, content|
            FileUtils.mkdir_p(File.dirname(file))
            File.write(file, content)
          end

          described_class.new(
            reporter: TurboTests::Reporter.new(start_time: Time.now, max_timings_count: 0),
            files:,
            seed: seed.to_s,
            fail_fast: nil,
            profile: false,
            retry_and_log_flaky_tests: false,
            ordered:,
          ).run
        end
      end

    [success, claimed_files]
  end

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

  it "dispatches larger file size tiers first while preserving seeded order within each tier" do
    seed = 42
    small_files = %w[small_1_spec.rb small_2_spec.rb small_3_spec.rb]
    medium_files = %w[medium_1_spec.rb medium_2_spec.rb medium_3_spec.rb]
    large_files = %w[large_1_spec.rb large_2_spec.rb large_3_spec.rb]
    files = small_files + medium_files + large_files
    seeded_files = files.shuffle(random: Random.new(seed))
    expected_order =
      seeded_files.select { |file| large_files.include?(file) } +
        seeded_files.select { |file| medium_files.include?(file) } +
        seeded_files.select { |file| small_files.include?(file) }

    written_files =
      small_files
        .to_h { |file| [file, spec_content(name: file, size_bytes: 150)] }
        .merge(medium_files.to_h { |file| [file, spec_content(name: file, size_bytes: 1_500)] })
        .merge(large_files.to_h { |file| [file, spec_content(name: file, size_bytes: 10_000)] })

    success, claimed_files = run_in_tmpdir(files:, written_files:, seed:)

    expect(success).to eq(true)
    expect(claimed_files).to eq(expected_order)
  end

  it "prioritizes core_features_spec.rb files ahead of larger ordinary specs" do
    seed = 42
    core_features_files = %w[
      plugins/example/spec/system/core_features_spec.rb
      spec/system/nested_core_features_spec.rb
    ]
    ordinary_files = %w[large_spec.rb small_spec.rb]
    files = ordinary_files + core_features_files
    seeded_core_features =
      files.shuffle(random: Random.new(seed)).select { |file| core_features_files.include?(file) }

    written_files = {
      "large_spec.rb" => spec_content(name: "large_spec.rb", size_bytes: 10_000),
      "small_spec.rb" => spec_content(name: "small_spec.rb", size_bytes: 150),
      "plugins/example/spec/system/core_features_spec.rb" =>
        spec_content(name: "core_features", size_bytes: 150),
      "spec/system/nested_core_features_spec.rb" =>
        spec_content(name: "nested_core_features", size_bytes: 150),
    }

    success, claimed_files = run_in_tmpdir(files:, written_files:, seed:)

    expect(success).to eq(true)
    expect(claimed_files).to eq([*seeded_core_features, "large_spec.rb", "small_spec.rb"])
  end

  it "preserves input order when ordered is true regardless of file sizes" do
    files = %w[small_spec.rb large_spec.rb spec/system/core_features_spec.rb]
    written_files = {
      "small_spec.rb" => spec_content(name: "small_spec.rb", size_bytes: 150),
      "large_spec.rb" => spec_content(name: "large_spec.rb", size_bytes: 10_000),
      "spec/system/core_features_spec.rb" => spec_content(name: "core_features", size_bytes: 150),
    }

    success, claimed_files = run_in_tmpdir(files:, written_files:, ordered: true)

    expect(success).to eq(true)
    expect(claimed_files).to eq(files)
  end

  it "handles nonexistent file paths without crashing queue preparation" do
    files = %w[missing_spec.rb existing_spec.rb]
    written_files = {
      "existing_spec.rb" => spec_content(name: "existing_spec.rb", size_bytes: 150),
    }

    success, _claimed_files = run_in_tmpdir(files:, written_files:)

    expect(success).to eq(false)
  end
end
