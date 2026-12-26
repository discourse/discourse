# frozen_string_literal: true

require "tmpdir"

RSpec.describe TurboTests::Runner do
  def stub_parallel_databases(count:)
    connection = instance_double(PG::Connection)
    allow(ParallelTests).to receive(:determine_number_of_processes).and_return(count)
    allow(PG).to receive(:connect).and_yield(connection)
    allow(connection).to receive(:exec).and_return(
      instance_double(PG::Result, column_values: (1..count).map { |n| "discourse_test_#{n}" }),
    )
  end

  it "dispatches files to workers in seeded order regardless of example counts" do
    seed = 42
    files = (1..8).map { |n| "file_#{n}_spec.rb" }
    seeded_files = files.shuffle(random: Random.new(seed))
    telemetry = instance_spy(TurboTests::Telemetry, env: {}, examples_path: nil)
    allow(TurboTests::Telemetry).to receive(:from_env).and_return(telemetry)
    stub_parallel_databases(count: 2)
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
    expect(claimed_files.first(seeded_files.size)).to eq(seeded_files)
  end

  it "shares slow running files across idle workers and runs each example once" do
    allow(TurboTests::Telemetry).to receive(:from_env).and_return(nil)
    stub_parallel_databases(count: 3)

    events = nil
    success =
      Dir.mktmpdir do |directory|
        Dir.chdir(directory) do
          File.write("fast_spec.rb", <<~RUBY)
            RSpec.describe "fast" do
              it("passes fast") do
                deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
                sleep 0.01 until File.exist?("slow_started") || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
                File.write("fast_done", "")
              end
            end
          RUBY

          File.write("slow_spec.rb", <<~RUBY)
            SLOW_SPEC_CONSTANT = :defined_once

            RSpec.shared_examples "shared work" do
              2.times do |n|
                it("shared \#{n}") do
                  deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
                  sleep 0.01 until File.exist?("fast_done") || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
                  sleep 0.08
                  File.open("events.log", "a") { |f| f.puts("example:shared_\#{n}:\#{ENV["TEST_ENV_NUMBER"]}") }
                end
              end
            end

            RSpec.describe "slow" do
              before(:all) do
                File.write("slow_started", "") if ENV["TEST_ENV_NUMBER"]
                File.open("events.log", "a") { |f| f.puts("before_all:\#{ENV["TEST_ENV_NUMBER"]}") }
              end

              after(:all) do
                File.open("events.log", "a") { |f| f.puts("after_all:\#{ENV["TEST_ENV_NUMBER"]}") }
              end

              it("multisite only", type: :multisite) do
                File.open("events.log", "a") { |f| f.puts("multisite:\#{ENV["TEST_ENV_NUMBER"].inspect}") }
              end

              it("direct example") do
                deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
                sleep 0.01 until File.exist?("fast_done") || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
                sleep 0.08
                File.open("events.log", "a") { |f| f.puts("example:direct:\#{ENV["TEST_ENV_NUMBER"]}") }
              end

              it("skipped example", skip: "not needed") { raise "should not run" }

              context "single large group" do
                6.times do |n|
                  it("large \#{n}") do
                    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
                    sleep 0.01 until File.exist?("fast_done") || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
                    sleep 0.08
                    File.open("events.log", "a") { |f| f.puts("example:large_\#{n}:\#{ENV["TEST_ENV_NUMBER"]}") }
                  end
                end
              end

              context "sibling group" do
                2.times do |n|
                  it("sibling \#{n}") do
                    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
                    sleep 0.01 until File.exist?("fast_done") || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
                    sleep 0.08
                    File.open("events.log", "a") { |f| f.puts("example:sibling_\#{n}:\#{ENV["TEST_ENV_NUMBER"]}") }
                  end
                end
              end

              include_examples "shared work"
            end
          RUBY

          result =
            described_class.new(
              reporter: TurboTests::Reporter.new(start_time: Time.now, max_timings_count: 0),
              files: %w[fast_spec.rb slow_spec.rb],
              seed: "1234",
              fail_fast: nil,
              profile: false,
              retry_and_log_flaky_tests: false,
              ordered: false,
            ).run
          events = File.readlines("events.log", chomp: true)
          result
        end
      end

    expect(success).to eq(true)

    example_rows = events.select { |line| line.start_with?("example:") }
    example_names = example_rows.map { |line| line.split(":")[1] }
    expected_names =
      ["direct"] + (0..5).map { |n| "large_#{n}" } + (0..1).map { |n| "sibling_#{n}" } +
        (0..1).map { |n| "shared_#{n}" }
    expect(example_names).to contain_exactly(*expected_names)

    workers_used = example_rows.map { |line| line.split(":")[2] }.uniq
    expect(workers_used.size).to be > 1

    before_all_workers =
      events.select { |line| line.start_with?("before_all:") }.map { |l| l.split(":")[1] }
    after_all_workers =
      events.select { |line| line.start_with?("after_all:") }.map { |l| l.split(":")[1] }
    expect(after_all_workers).to match_array(before_all_workers)

    expect(events.select { |line| line.start_with?("multisite:") }).to eq(["multisite:nil"])
  end

  it "reports each example once when a shared group fails in before(:all)" do
    allow(TurboTests::Telemetry).to receive(:from_env).and_return(nil)
    stub_parallel_databases(count: 2)

    reporter = TurboTests::Reporter.new(start_time: Time.now, max_timings_count: 0)
    workers = nil
    success =
      Dir.mktmpdir do |directory|
        Dir.chdir(directory) do
          File.write("fast_spec.rb", <<~RUBY)
            RSpec.describe "fast" do
              it("passes") do
                deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
                sleep 0.01 until File.exist?("slow_started") || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
                File.write("fast_done", "")
              end
            end
          RUBY

          File.write("failing_hook_spec.rb", <<~RUBY)
            RSpec.describe "failing hook", order: :defined do
              before(:all) { File.write("slow_started", "") }

              context "slow passing group" do
                4.times do |n|
                  it("passes \#{n}") do
                    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
                    sleep 0.01 until File.exist?("fast_done") || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
                    sleep 0.08
                    File.open("workers.log", "a") { |f| f.puts(ENV["TEST_ENV_NUMBER"]) }
                  end
                end
              end

              context "broken hook group" do
                before(:all) do
                  File.open("workers.log", "a") { |f| f.puts(ENV["TEST_ENV_NUMBER"]) }
                  sleep 0.05
                  raise "hook boom"
                end

                3.times do |n|
                  it("fails \#{n}") { expect(true).to eq(true) }
                end
              end
            end
          RUBY

          result =
            described_class.new(
              reporter:,
              files: %w[fast_spec.rb failing_hook_spec.rb],
              seed: "42",
              fail_fast: nil,
              profile: false,
              retry_and_log_flaky_tests: false,
              ordered: false,
            ).run
          workers = File.readlines("workers.log", chomp: true).uniq
          result
        end
      end

    expect(success).to eq(false)
    expect(workers.size).to eq(2)
    expect(reporter.failed_examples.size).to eq(3)
    expect(reporter.failed_examples.map(&:full_description)).to contain_exactly(
      "failing hook broken hook group fails 0",
      "failing hook broken hook group fails 1",
      "failing hook broken hook group fails 2",
    )
  end

  it "claims distinct sibling groups without splitting while untouched groups remain" do
    allow(TurboTests::Telemetry).to receive(:from_env).and_return(nil)
    stub_parallel_databases(count: 2)

    events = nil
    success =
      Dir.mktmpdir do |directory|
        Dir.chdir(directory) do
          File.write("fast_spec.rb", <<~RUBY)
            RSpec.describe "fast" do
              it("passes") do
                deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
                sleep 0.01 until File.exist?("slow_started") || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
                File.write("fast_done", "")
              end
            end
          RUBY

          File.write("grouped_spec.rb", <<~RUBY)
            RSpec.describe "grouped", order: :defined do
              before(:all) { File.write("slow_started", "") }

              4.times do |g|
                context "group \#{g}" do
                  before(:all) do
                    File.open("events.log", "a") { |f| f.puts("hook:\#{g}:\#{ENV["TEST_ENV_NUMBER"]}") }
                  end

                  2.times do |e|
                    it("example \#{g}_\#{e}") do
                      if g == 0 && e == 0
                        deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
                        sleep 0.01 until File.exist?("fast_done") || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
                      end
                      sleep 0.08
                      File.open("events.log", "a") { |f| f.puts("example:\#{g}_\#{e}:\#{ENV["TEST_ENV_NUMBER"]}") }
                    end
                  end
                end
              end
            end
          RUBY

          result =
            described_class.new(
              reporter: TurboTests::Reporter.new(start_time: Time.now, max_timings_count: 0),
              files: %w[fast_spec.rb grouped_spec.rb],
              seed: "99",
              fail_fast: nil,
              profile: false,
              retry_and_log_flaky_tests: false,
              ordered: false,
            ).run
          events = File.readlines("events.log", chomp: true)
          result
        end
      end

    expect(success).to eq(true)
    example_rows = events.select { |line| line.start_with?("example:") }
    expect(example_rows.map { |l| l.split(":")[1] }).to contain_exactly(
      "0_0",
      "0_1",
      "1_0",
      "1_1",
      "2_0",
      "2_1",
      "3_0",
      "3_1",
    )
    expect(example_rows.map { |l| l.split(":")[2] }.uniq.size).to eq(2)
    hook_rows = events.select { |line| line.start_with?("hook:") }
    expect(hook_rows.first(4).map { |l| l.split(":")[1] }).to contain_exactly("0", "1", "2", "3")
  end

  it "continues sibling groups and queued files after a nested after(:all) error" do
    allow(TurboTests::Telemetry).to receive(:from_env).and_return(nil)
    stub_parallel_databases(count: 1)

    events = nil
    success =
      Dir.mktmpdir do |directory|
        Dir.chdir(directory) do
          File.write("after_hook_spec.rb", <<~RUBY)
            RSpec.describe "after hook", order: :defined do
              context "a" do
                after(:all) { raise "after boom" }

                it("runs a") { File.open("events.log", "a") { |f| f.puts("a") } }
              end

              context "b" do
                it("runs b") { File.open("events.log", "a") { |f| f.puts("b") } }
              end
            end
          RUBY

          File.write("second_spec.rb", <<~RUBY)
            RSpec.describe "second" do
              it("runs second") { File.open("events.log", "a") { |f| f.puts("second") } }
            end
          RUBY

          files = %w[after_hook_spec.rb second_spec.rb]
          seed =
            (1..100).find { |s| files.shuffle(random: Random.new(s)).first == "after_hook_spec.rb" }
          result =
            described_class.new(
              reporter: TurboTests::Reporter.new(start_time: Time.now, max_timings_count: 0),
              files:,
              seed: seed.to_s,
              fail_fast: nil,
              profile: false,
              retry_and_log_flaky_tests: false,
              ordered: false,
            ).run
          events = File.readlines("events.log", chomp: true)
          result
        end
      end

    expect(success).to eq(false)
    expect(events).to eq(%w[a b second])
  end

  it "fails with an error when workers load different example definitions for a shared file" do
    allow(TurboTests::Telemetry).to receive(:from_env).and_return(nil)
    stub_parallel_databases(count: 2)

    messages = []
    reporter = TurboTests::Reporter.new(start_time: Time.now, max_timings_count: 0)
    allow(reporter).to receive(:message) { |text| messages << text }
    success =
      Dir.mktmpdir do |directory|
        Dir.chdir(directory) do
          File.write("fast_spec.rb", <<~RUBY)
            RSpec.describe "fast" do
              it("passes") do
                deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
                sleep 0.01 until File.exist?("slow_started") || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
                File.write("fast_done", "")
              end
            end
          RUBY

          File.write("drifting_spec.rb", <<~RUBY)
            RSpec.describe "drifting", order: :defined do
              before(:all) { File.write("slow_started", "") }

              if ENV["TEST_ENV_NUMBER"] == "1"
                it("worker one extra") do
                  deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
                  sleep 0.01 until File.exist?("fast_done") || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
                  sleep 0.08
                end
              end

              4.times do |n|
                it("common \#{n}") do
                  deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
                  sleep 0.01 until File.exist?("fast_done") || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
                  sleep 0.08
                end
              end

              if ENV["TEST_ENV_NUMBER"] != "1"
                it("worker two extra") { sleep 0.08 }
              end
            end
          RUBY

          described_class.new(
            reporter:,
            files: %w[fast_spec.rb drifting_spec.rb],
            seed: "55",
            fail_fast: nil,
            profile: false,
            retry_and_log_flaky_tests: false,
            ordered: false,
          ).run
        end
      end

    expect(success).to eq(false)
    expect(messages).to include("Inconsistent example definitions loaded for drifting_spec.rb.")
  end

  it "fails with an error when workers load different example IDs for a shared file" do
    allow(TurboTests::Telemetry).to receive(:from_env).and_return(nil)
    stub_parallel_databases(count: 2)

    messages = []
    reporter = TurboTests::Reporter.new(start_time: Time.now, max_timings_count: 0)
    allow(reporter).to receive(:message) { |text| messages << text }
    success =
      Dir.mktmpdir do |directory|
        Dir.chdir(directory) do
          File.write("fast_spec.rb", <<~RUBY)
            RSpec.describe "fast" do
              it("passes") do
                deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
                sleep 0.01 until File.exist?("slow_started") || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
                File.write("fast_done", "")
              end
            end
          RUBY

          File.write("extra_id_spec.rb", <<~RUBY)
            RSpec.describe "extra id", order: :defined do
              before(:all) { File.write("slow_started", "") }

              4.times do |n|
                it("common \#{n}") do
                  deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
                  sleep 0.01 until File.exist?("fast_done") || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
                  sleep 0.08
                end
              end

              if ENV["TEST_ENV_NUMBER"] == "1"
                it("worker one only") { sleep 0.08 }
              end
            end
          RUBY

          described_class.new(
            reporter:,
            files: %w[fast_spec.rb extra_id_spec.rb],
            seed: "55",
            fail_fast: nil,
            profile: false,
            retry_and_log_flaky_tests: false,
            ordered: false,
          ).run
        end
      end

    expect(success).to eq(false)
    expect(messages).to include(
      a_string_starting_with("Inconsistent example IDs loaded for extra_id_spec.rb:"),
    )
  end

  it "executes dynamically created example groups run inside an example" do
    allow(TurboTests::Telemetry).to receive(:from_env).and_return(nil)
    stub_parallel_databases(count: 1)

    ran_inner = false
    success =
      Dir.mktmpdir do |directory|
        Dir.chdir(directory) do
          File.write("dynamic_group_spec.rb", <<~RUBY)
            RSpec.describe "outer" do
              it "runs a dynamic inner group" do
                inner =
                  RSpec.describe("inner") do
                    it("executes inner body") { File.write("inner_ran", "yes") }
                  end
                expect(inner.run(RSpec::Core::NullReporter)).to eq(true)
              end
            end
          RUBY

          result =
            described_class.new(
              reporter: TurboTests::Reporter.new(start_time: Time.now, max_timings_count: 0),
              files: %w[dynamic_group_spec.rb],
              seed: "42",
              fail_fast: nil,
              profile: false,
              retry_and_log_flaky_tests: false,
              ordered: false,
            ).run
          ran_inner = File.exist?("inner_ran")
          result
        end
      end

    expect(success).to eq(true)
    expect(ran_inner).to eq(true)
  end

  it "reproduces order dependent failures from shared files via the emitted replay command" do
    allow(TurboTests::Telemetry).to receive(:from_env).and_return(nil)
    stub_parallel_databases(count: 2)

    reporter = TurboTests::Reporter.new(start_time: Time.now, max_timings_count: 0)
    replay_reporter = TurboTests::Reporter.new(start_time: Time.now, max_timings_count: 0)
    replay_commands = nil
    replay_success = nil
    success =
      Dir.mktmpdir do |directory|
        Dir.chdir(directory) do
          File.write("fast_spec.rb", <<~RUBY)
            RSpec.describe "fast" do
              it("passes") do
                deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
                sleep 0.01 until File.exist?("slow_started") || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
                File.write("fast_done", "")
              end
            end
          RUBY

          File.write("order_dependent_spec.rb", <<~RUBY)
            $shared_order_flag = false

            RSpec.describe "order dependent", order: :defined do
              before(:all) { File.write("slow_started", "") }

              context "group A" do
                it("a1") do
                  deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
                  sleep 0.01 until File.exist?("fast_done") || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
                  sleep 0.1
                end

                it("a2") do
                  deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
                  sleep 0.01 until File.exist?("b_done") || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
                  sleep 0.1
                end

                it("a3 fails after b1") do
                  expect($shared_order_flag).to eq(false)
                end

                it("a4 also fails after b1") do
                  expect($shared_order_flag).to eq(false)
                end
              end

              context "group B" do
                it("b1 sets state") do
                  $shared_order_flag = true
                  File.write("b_done", "")
                end
              end
            end
          RUBY

          result =
            described_class.new(
              reporter:,
              files: %w[fast_spec.rb order_dependent_spec.rb],
              seed: "77",
              fail_fast: nil,
              profile: false,
              retry_and_log_flaky_tests: false,
              ordered: false,
            ).run
          replay_commands = reporter.failed_examples.map(&:command_string).uniq

          if replay_commands.size == 1
            tokens = Shellwords.split(replay_commands.first)
            selectors = tokens.drop(4)
            replay_success =
              described_class.new(
                reporter: replay_reporter,
                files: selectors,
                seed: "77",
                fail_fast: nil,
                profile: false,
                retry_and_log_flaky_tests: false,
                ordered: true,
              ).run
          end

          result
        end
      end

    expect(success).to eq(false)
    expect(replay_commands.size).to eq(1)
    expect(replay_commands.first).to include("bin/turbo_rspec --ordered --seed 77")
    expect(replay_commands.first).to match(/order_dependent_spec\.rb\\\[[0-9:,]+\\\]/)
    expect(replay_success).to eq(false)
    expect(replay_reporter.failed_examples.map(&:full_description)).to eq(
      reporter.failed_examples.map(&:full_description),
    )
  end

  it "runs custom mutating ordering strategies only once per group" do
    allow(TurboTests::Telemetry).to receive(:from_env).and_return(nil)
    stub_parallel_databases(count: 1)

    order = nil
    success =
      Dir.mktmpdir do |directory|
        Dir.chdir(directory) do
          File.write("mutating_order_spec.rb", <<~RUBY)
            RSpec.configure do |config|
              config.register_ordering(:reverse_in_place) { |items| items.reverse! }
            end

            RSpec.describe "mutating order", order: :reverse_in_place do
              it("first") { File.open("order.log", "a") { |f| f.puts("first") } }
              it("second") { File.open("order.log", "a") { |f| f.puts("second") } }
              it("third") { File.open("order.log", "a") { |f| f.puts("third") } }
            end
          RUBY

          result =
            described_class.new(
              reporter: TurboTests::Reporter.new(start_time: Time.now, max_timings_count: 0),
              files: %w[mutating_order_spec.rb],
              seed: "42",
              fail_fast: nil,
              profile: false,
              retry_and_log_flaky_tests: false,
              ordered: false,
            ).run
          order = File.readlines("order.log", chomp: true)
          result
        end
      end

    expect(success).to eq(true)
    expect(order).to eq(%w[third second first])
  end

  it "preserves line and scoped ID CLI filters in regular and multisite replay commands" do
    allow(TurboTests::Telemetry).to receive(:from_env).and_return(nil)
    stub_parallel_databases(count: 1)

    regular_line_reporter = TurboTests::Reporter.new(start_time: Time.now, max_timings_count: 0)
    regular_id_reporter = TurboTests::Reporter.new(start_time: Time.now, max_timings_count: 0)
    multisite_reporter = TurboTests::Reporter.new(start_time: Time.now, max_timings_count: 0)

    Dir.mktmpdir do |directory|
      Dir.chdir(directory) do
        File.write("filtered_spec.rb", <<~RUBY)
          RSpec.describe "filtered" do
            it("passes") { expect(true).to eq(true) }
            it("fails") { expect(true).to eq(false) }
          end
        RUBY

        File.write("ms_a_spec.rb", <<~RUBY)
          RSpec.describe "ms a", type: :multisite do
            it("passes") { expect(true).to eq(true) }
            it("fails in a") { expect(true).to eq(false) }
          end
        RUBY

        File.write("ms_b_spec.rb", <<~RUBY)
          RSpec.describe "ms b", type: :multisite do
            it("passes in b") { expect(true).to eq(true) }
          end
        RUBY

        described_class.new(
          reporter: regular_line_reporter,
          files: %w[filtered_spec.rb:3],
          seed: "19",
          fail_fast: nil,
          profile: false,
          retry_and_log_flaky_tests: false,
          ordered: false,
        ).run

        described_class.new(
          reporter: regular_id_reporter,
          files: %w[filtered_spec.rb[1:2]],
          seed: "19",
          fail_fast: nil,
          profile: false,
          retry_and_log_flaky_tests: false,
          ordered: true,
        ).run

        described_class.new(
          reporter: multisite_reporter,
          files: %w[ms_a_spec.rb:3 ms_b_spec.rb:2],
          seed: "19",
          fail_fast: nil,
          profile: false,
          retry_and_log_flaky_tests: false,
          ordered: false,
        ).run
      end
    end

    expect(regular_line_reporter.failed_examples.first.command_string).to eq(
      "bin/turbo_rspec --ordered --seed 19 filtered_spec.rb\\[1:2\\]",
    )
    expect(regular_id_reporter.failed_examples.first.command_string).to eq(
      "bin/turbo_rspec --ordered --seed 19 filtered_spec.rb\\[1:2\\]",
    )
    multisite_command = multisite_reporter.failed_examples.first.command_string
    expect(multisite_command).to include("bin/rspec --tag type:multisite --seed 19")
    expect(multisite_command).to include("ms_a_spec.rb\\[1:2\\]")
    expect(multisite_command).to include("ms_b_spec.rb\\[1:1\\]")
    expect(multisite_command).not_to include("ms_b_spec.rb\\[1:2\\]")
  end

  it "stops cleanly without hanging parked workers when a file fails to load" do
    allow(TurboTests::Telemetry).to receive(:from_env).and_return(nil)
    stub_parallel_databases(count: 2)

    reporter = TurboTests::Reporter.new(start_time: Time.now, max_timings_count: 0)
    success =
      Dir.mktmpdir do |directory|
        Dir.chdir(directory) do
          File.write("fast_spec.rb", <<~RUBY)
            RSpec.describe "fast" do
              it("passes") { expect(true).to eq(true) }
            end
          RUBY

          File.write("broken_spec.rb", "raise 'load failure'\n")

          described_class.new(
            reporter:,
            files: %w[fast_spec.rb broken_spec.rb],
            seed: "11",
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
