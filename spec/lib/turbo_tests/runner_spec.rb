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
    multisite_claimed_files = []
    allow(telemetry).to receive(:record_claim) do |worker_id, file:|
      if worker_id == "multisite"
        multisite_claimed_files << file
      else
        claimed_files << file
      end
    end

    messages = []
    reporter = TurboTests::Reporter.new(start_time: Time.now, max_timings_count: 0)
    message_collector =
      Struct.new(:messages) do
        def message(notification)
          messages << notification.message
        end
      end
    reporter.add_formatter(message_collector.new(messages))

    success =
      Dir.mktmpdir do |directory|
        Dir.chdir(directory) do
          written_files.each do |file, content|
            FileUtils.mkdir_p(File.dirname(file))
            File.write(file, content)
          end

          described_class.new(
            reporter:,
            files:,
            seed: seed.to_s,
            fail_fast: nil,
            profile: false,
            retry_and_log_flaky_tests: false,
            ordered:,
          ).run
        end
      end

    { success:, claimed_files:, multisite_claimed_files:, messages: }
  end

  it "dispatches files to workers in seeded order regardless of example counts" do
    seed = 42
    files = (1..8).map { |number| "file_#{number}_spec.rb" }
    seeded_files = files.shuffle(random: Random.new(seed))
    written_files = files.to_h { |file| [file, <<~RUBY] }
          RSpec.describe "#{file}" do
            it("loads every file first", type: :multisite) { File.write("loaded", "") }
            #{file == seeded_files.last ? 20 : 1}.times do |index|
              it("passes \#{index}") do
                deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
                until File.exist?("loaded")
                  raise "timed out waiting for multisite load" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
                  sleep 0.01
                end
              end
            end
          end
        RUBY

    result = run_in_tmpdir(files:, written_files:, seed:, processes: 2)

    expect(result[:success]).to eq(true)
    expect(result[:claimed_files]).to eq(seeded_files)
  end

  it "dispatches larger file size tiers first while preserving seeded order within each tier" do
    seed = 42
    empty_files = %w[empty_spec.rb]
    tiny_files = %w[tiny_spec.rb]
    small_files = %w[small_1_spec.rb small_2_spec.rb small_3_spec.rb]
    medium_files = %w[medium_1_spec.rb medium_2_spec.rb medium_3_spec.rb]
    large_files = %w[large_1_spec.rb large_2_spec.rb large_3_spec.rb]
    files = empty_files + tiny_files + small_files + medium_files + large_files
    seeded_files = files.shuffle(random: Random.new(seed))
    expected_order =
      [large_files, medium_files, small_files, tiny_files, empty_files].flat_map do |tier|
        seeded_files.select { |file| tier.include?(file) }
      end

    written_files = {
      "empty_spec.rb" => "",
      "tiny_spec.rb" => spec_content(name: "tiny_spec.rb", size_bytes: 127),
      "small_1_spec.rb" => spec_content(name: "small_1_spec.rb", size_bytes: 128),
      "small_2_spec.rb" => spec_content(name: "small_2_spec.rb", size_bytes: 190),
      "small_3_spec.rb" => spec_content(name: "small_3_spec.rb", size_bytes: 255),
      "medium_1_spec.rb" => spec_content(name: "medium_1_spec.rb", size_bytes: 1_100),
      "medium_2_spec.rb" => spec_content(name: "medium_2_spec.rb", size_bytes: 1_500),
      "medium_3_spec.rb" => spec_content(name: "medium_3_spec.rb", size_bytes: 1_900),
      "large_1_spec.rb" => spec_content(name: "large_1_spec.rb", size_bytes: 9_000),
      "large_2_spec.rb" => spec_content(name: "large_2_spec.rb", size_bytes: 12_000),
      "large_3_spec.rb" => spec_content(name: "large_3_spec.rb", size_bytes: 15_000),
    }
    exact_size_order = files.sort_by { |file| -written_files.fetch(file).bytesize }

    result = run_in_tmpdir(files:, written_files:, seed:)

    expect(result[:success]).to eq(true)
    expect(result[:claimed_files]).to eq(expected_order)
    expect(result[:claimed_files]).not_to eq(exact_size_order)
    expect(result[:multisite_claimed_files]).to eq(files)
  end

  it "prioritizes core_features_spec.rb files ahead of larger ordinary specs" do
    seed = 42
    core_features_files = %w[
      plugins/example/spec/system/core_features_spec.rb
      spec/system/nested_core_features_spec.rb
    ]
    small_ordinary_files = %w[small_spec.rb spec/system/score_features_spec.rb]
    files = ["large_spec.rb", *small_ordinary_files, *core_features_files]
    seeded_files = files.shuffle(random: Random.new(seed))
    seeded_core_features = seeded_files.select { |file| core_features_files.include?(file) }
    seeded_small_ordinary = seeded_files.select { |file| small_ordinary_files.include?(file) }

    written_files = {
      "large_spec.rb" => spec_content(name: "large_spec.rb", size_bytes: 10_000),
      "small_spec.rb" => spec_content(name: "small_spec.rb", size_bytes: 150),
      "spec/system/score_features_spec.rb" => spec_content(name: "score_features", size_bytes: 150),
      "plugins/example/spec/system/core_features_spec.rb" =>
        spec_content(name: "core_features", size_bytes: 150),
      "spec/system/nested_core_features_spec.rb" =>
        spec_content(name: "nested_core_features", size_bytes: 150),
    }

    result = run_in_tmpdir(files:, written_files:, seed:)

    expect(result[:success]).to eq(true)
    expect(result[:claimed_files]).to eq(
      [*seeded_core_features, "large_spec.rb", *seeded_small_ordinary],
    )
  end

  it "preserves input order when ordered is true regardless of file sizes" do
    files = %w[small_spec.rb large_spec.rb spec/system/core_features_spec.rb]
    written_files = {
      "small_spec.rb" => spec_content(name: "small_spec.rb", size_bytes: 150),
      "large_spec.rb" => spec_content(name: "large_spec.rb", size_bytes: 10_000),
      "spec/system/core_features_spec.rb" => spec_content(name: "core_features", size_bytes: 150),
    }

    result = run_in_tmpdir(files:, written_files:, ordered: true)

    expect(result[:success]).to eq(true)
    expect(result[:claimed_files]).to eq(files)
  end

  it "handles nonexistent file paths without crashing queue preparation" do
    files = %w[missing_spec.rb existing_spec.rb]
    written_files = {
      "existing_spec.rb" => spec_content(name: "existing_spec.rb", size_bytes: 150),
    }

    result = run_in_tmpdir(files:, written_files:)

    expect(result[:success]).to eq(false)
    expect(result[:messages]).to include(a_string_including("missing_spec.rb"))
    expect(result[:claimed_files].first).not_to eq("missing_spec.rb")
  end
end
