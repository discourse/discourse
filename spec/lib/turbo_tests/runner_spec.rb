# frozen_string_literal: true

require "turbo_tests"

RSpec.describe TurboTests::Runner do
  let(:tmp_dir) { Dir.mktmpdir("turbo_runner_spec", Rails.root.join("tmp")) }
  let(:reporter) do
    instance_double(
      TurboTests::Reporter,
      start: nil,
      finish: nil,
      message: nil,
      examples_ran?: true,
      failed_examples: [],
      error_outside_of_examples: nil,
    )
  end

  after { FileUtils.rm_rf(tmp_dir) }

  def create_spec_files(names)
    names.map do |name|
      path = File.join(tmp_dir, name)
      File.write(path, "")
      Pathname.new(path).relative_path_from(Pathname.pwd).to_s
    end
  end

  def run_with_fake_workers(files:, seed:, counts:, worker_count: 2, delay_counts_until_claims: 0)
    dispatched = []
    threads = []
    mutex = Mutex.new
    cv = ConditionVariable.new
    counts_sent = false
    drained = false
    success_status = instance_double(Process::Status, success?: true, exitstatus: 0)
    pg_result =
      instance_double(PG::Result, column_values: (1..worker_count).map { "discourse_test_#{it}" })
    pg_conn = instance_double(PG::Connection, exec: pg_result)

    allow(PG).to receive(:connect).and_yield(pg_conn)
    allow(ParallelTests).to receive(:determine_number_of_processes).and_return(worker_count)
    allow(TurboTests::Telemetry).to receive(:from_env).and_return(nil)

    allow(TurboTests::ProcessSession).to receive(:new) do |env:, redirects:, **|
      socket = redirects.fetch(3).dup
      worker_id = env["TEST_ENV_NUMBER"] || "multisite"
      thread =
        Thread.new do
          socket.puts(JSON.generate(type: "boot"))
          setup = JSON.parse(socket.gets)

          if worker_id == "multisite"
            if setup["report_example_counts"]
              mutex.synchronize do
                cv.wait(mutex) while !drained && dispatched.size < delay_counts_until_claims
              end
              socket.puts(JSON.generate(type: "example_counts", counts:))
            end

            loop do
              socket.puts(JSON.generate(type: "ready"))
              reply = JSON.parse(socket.gets)
              mutex.synchronize do
                counts_sent = true
                cv.broadcast
              end
              break if reply.fetch("files").empty?
            end
          elsif worker_id == "1"
            loop do
              mutex.synchronize do
                if dispatched.size == delay_counts_until_claims
                  cv.wait(mutex) until counts_sent || drained
                end
              end

              socket.puts(JSON.generate(type: "ready"))
              reply = JSON.parse(socket.gets)
              batch = reply.fetch("files")
              if batch.empty?
                mutex.synchronize do
                  drained = true
                  cv.broadcast
                end
                break
              end

              mutex.synchronize do
                dispatched.concat(batch)
                cv.broadcast
              end
            end
          else
            mutex.synchronize { cv.wait(mutex) until drained }
            socket.puts(JSON.generate(type: "ready"))
            socket.gets
          end

          socket.puts(
            JSON.generate(
              type: "worker_finished",
              success: true,
              fail_if_no_examples: false,
              empty_filter_fallback: false,
            ),
          )
        ensure
          mutex.synchronize do
            if worker_id == "multisite"
              counts_sent = true
            elsif worker_id == "1"
              drained = true
            end
            cv.broadcast
          end
          socket.close
        end
      threads << thread

      fake_session = instance_double(TurboTests::ProcessSession)
      allow(fake_session).to receive(:running?) { thread.alive? }
      allow(fake_session).to receive(:status) do
        thread.join
        success_status
      end
      allow(fake_session).to receive(:stop) do
        thread.join
        true
      end
      fake_session
    end

    allow(TurboTests::ProcessSession).to receive(:stop_all).and_return(true)

    runner =
      described_class.new(
        reporter:,
        files:,
        seed: seed.to_s,
        fail_fast: nil,
        profile: false,
        retry_and_log_flaky_tests: false,
        ordered: false,
      )

    expect(runner.run).to eq(true)
    dispatched
  ensure
    mutex.synchronize do
      counts_sent = true
      drained = true
      cv.broadcast
    end
    threads.each { |thread| thread.join(5) }
  end

  it "preserves the seeded first round, prioritizes the larger half next, and keeps the light half in seeded order" do
    files = create_spec_files((1..10).map { |i| format("f%02d_spec.rb", i) })
    seed = 42
    seeded = files.shuffle(random: Random.new(seed))
    first_round = seeded.first(2)
    waiting = seeded.drop(2)

    counts = {
      waiting[0] => 2,
      waiting[1] => 5,
      waiting[2] => 1,
      waiting[3] => 177,
      waiting[4] => 4,
      waiting[5] => 90,
      waiting[6] => 3,
      waiting[7] => 40,
    }

    dispatched = run_with_fake_workers(files:, seed:, counts:, worker_count: 2)

    expect(dispatched.first(2)).to eq(first_round)
    expect(dispatched[2, 4]).to eq([waiting[3], waiting[5], waiting[7], waiting[1]])
    expect(dispatched[6, 4]).to eq([waiting[0], waiting[2], waiting[4], waiting[6]])
  end

  it "prioritizes remaining waiting files when example counts arrive after workers pass the first round" do
    files = create_spec_files((1..8).map { |i| format("late_%02d_spec.rb", i) })
    seed = 7
    seeded = files.shuffle(random: Random.new(seed))
    remaining = seeded.drop(4)

    counts = seeded.to_h { |file| [file, 10] }
    counts[remaining[0]] = 2
    counts[remaining[1]] = 20
    counts[remaining[2]] = 3
    counts[remaining[3]] = 15

    dispatched =
      run_with_fake_workers(files:, seed:, counts:, worker_count: 2, delay_counts_until_claims: 4)

    expect(dispatched.first(4)).to eq(seeded.first(4))
    expect(dispatched[4, 2]).to eq([remaining[1], remaining[3]])
    expect(dispatched[6, 2]).to eq([remaining[0], remaining[2]])
  end

  it "keeps the seeded queue unchanged when example counts are empty" do
    files = create_spec_files((1..6).map { |i| format("empty_%02d_spec.rb", i) })
    seed = 19
    seeded = files.shuffle(random: Random.new(seed))

    dispatched = run_with_fake_workers(files:, seed:, counts: {}, worker_count: 2)

    expect(dispatched).to eq(seeded)
  end
end
