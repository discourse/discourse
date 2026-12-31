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

  def run_with_files(files_by_name, seed:)
    telemetry = instance_spy(TurboTests::Telemetry, env: {}, examples_path: nil)
    connection = instance_double(PG::Connection)
    allow(TurboTests::Telemetry).to receive(:from_env).and_return(telemetry)
    allow(ParallelTests).to receive(:determine_number_of_processes).and_return(1)
    allow(PG).to receive(:connect).and_yield(connection)
    allow(connection).to receive(:exec).and_return(
      instance_double(PG::Result, column_values: %w[discourse_test_1]),
    )
    claimed_files = []
    allow(telemetry).to receive(:record_claim) do |worker_id, file:|
      claimed_files << file if worker_id != "multisite"
    end

    success =
      Dir.mktmpdir do |directory|
        Dir.chdir(directory) do
          files_by_name.each { |file, content| File.write(file, content) }

          described_class.new(
            reporter: TurboTests::Reporter.new(start_time: Time.now, max_timings_count: 0),
            files: files_by_name.keys,
            seed: seed.to_s,
            fail_fast: nil,
            profile: false,
            retry_and_log_flaky_tests: false,
            ordered: false,
          ).run
        end
      end

    [success, claimed_files]
  end

  def plain_spec_content(file, extra_bytes: 0)
    <<~RUBY
      RSpec.describe "#{file}" do
        it "passes" do
          expect("#{"x" * extra_bytes}".bytesize).to eq(#{extra_bytes})
        end
      end
    RUBY
  end

  it "keeps the first half in seeded order and sorts the second half largest KiB first" do
    seed = 42
    files = (1..8).map { |index| "file_#{index}_spec.rb" }
    seeded_files = files.shuffle(random: Random.new(seed))
    first_half = seeded_files.first(4)
    second_half = seeded_files.last(4)

    extra_bytes_by_file = {
      first_half[0] => 0,
      first_half[1] => 6144,
      first_half[2] => 2048,
      first_half[3] => 10_240,
      second_half[0] => 1024,
      second_half[1] => 5120,
      second_half[2] => 3072,
      second_half[3] => 5500,
    }
    files_by_name =
      files.to_h { |file| [file, plain_spec_content(file, extra_bytes: extra_bytes_by_file[file])] }

    success, claimed_files = run_with_files(files_by_name, seed:)

    expect(success).to eq(true)
    expect(claimed_files).to eq(
      first_half + [second_half[1], second_half[3], second_half[2], second_half[0]],
    )
  end

  it "schedules tiny shared-example wrapper specs ahead of tiny plain specs in the second half" do
    seed = 42
    files = (1..8).map { |index| "file_#{index}_spec.rb" }
    seeded_files = files.shuffle(random: Random.new(seed))
    first_half = seeded_files.first(4)
    second_half = seeded_files.last(4)

    files_by_name = files.to_h { |file| [file, plain_spec_content(file)] }
    files_by_name[second_half[1]] = plain_spec_content(second_half[1], extra_bytes: 3072)
    files_by_name[second_half[2]] = <<~RUBY
      RSpec.shared_examples "tiny shared example" do
        it("passes") { expect(true).to eq(true) }
      end

      RSpec.describe "#{second_half[2]}" do
        it_behaves_like "tiny shared example"
      end
    RUBY
    files_by_name[second_half[3]] = <<~RUBY
      RSpec.shared_examples "tiny included example" do
        it("passes") { expect(true).to eq(true) }
      end

      RSpec.describe "#{second_half[3]}" do
        include_examples "tiny included example"
      end
    RUBY

    success, claimed_files = run_with_files(files_by_name, seed:)

    expect(success).to eq(true)
    expect(claimed_files).to eq(
      first_half + [second_half[2], second_half[3], second_half[1], second_half[0]],
    )
  end
end
