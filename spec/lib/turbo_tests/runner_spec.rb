# frozen_string_literal: true

require "tmpdir"

RSpec.describe TurboTests::Runner do
  def run_with_seed(seed:, files:, contents_by_file:, ordered: false)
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

    sizes = {}
    success =
      Dir.mktmpdir do |directory|
        Dir.chdir(directory) do
          contents_by_file.each do |file, content|
            File.write(file, content)
            sizes[file] = File.size(file)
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

    { success:, claimed_files:, sizes: }
  end

  let(:files) { (1..8).map { |n| "file_#{n}_spec.rb" } }
  let(:contents_by_file) do
    padding_ranks = [5, 2, 8, 1, 7, 3, 6, 4]
    files.each_with_index.to_h do |file, index|
      padding = "# #{"x" * (padding_ranks[index] * 80)}\n"
      [file, <<~RUBY]
          #{padding}
          RSpec.describe "#{file}" do
            it("passes") { expect(true).to eq(true) }
          end
        RUBY
    end
  end

  it "repeats the same dispatch order for a given seed" do
    first_run = run_with_seed(seed: 42, files:, contents_by_file:)
    second_run = run_with_seed(seed: 42, files:, contents_by_file:)

    expect(first_run[:success]).to eq(true)
    expect(second_run[:success]).to eq(true)
    expect(first_run[:claimed_files]).to match_array(files)
    expect(first_run[:claimed_files]).to eq(second_run[:claimed_files])
  end

  it "keeps the first half in seeded shuffle order and sorts the second half largest first" do
    run_42 = run_with_seed(seed: 42, files:, contents_by_file:)
    run_43 = run_with_seed(seed: 43, files:, contents_by_file:)

    expect(run_42[:success]).to eq(true)
    expect(run_43[:success]).to eq(true)

    { 42 => run_42, 43 => run_43 }.each do |seed, result|
      expected_first_half = files.shuffle(random: Random.new(seed)).first(4)
      expect(result[:claimed_files].first(4)).to eq(expected_first_half)

      tail = result[:claimed_files].last(4)
      expect(tail).to eq(tail.sort_by { |file| -result[:sizes].fetch(file) })
    end
  end

  it "preserves the supplied order when ordered is true" do
    result = run_with_seed(seed: 42, files:, contents_by_file:, ordered: true)

    expect(result[:success]).to eq(true)
    expect(result[:claimed_files]).to eq(files)
  end

  it "does not crash queue preparation when a file does not exist" do
    result =
      run_with_seed(
        seed: 42,
        files: [*files.first(2), "missing_spec.rb"],
        contents_by_file: contents_by_file.slice(*files.first(2)),
      )

    expect(result[:success]).to eq(false)
  end
end
