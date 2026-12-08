# frozen_string_literal: true

RSpec.describe Discourse::ForkQuiesce do
  let(:test_allowed_thread_names) do
    described_class::ALLOWED_THREAD_NAMES + ["RSpec timeout backtraces"]
  end

  def without_message_bus_subscriber
    was_listening = MessageBus.listening?
    if was_listening
      MessageBus.backend_instance.global_unsubscribe
      MessageBus.instance_variable_get(:@subscriber_thread)&.join(5)
    end
    yield
  ensure
    MessageBus.after_fork if was_listening && !MessageBus.listening?
  end

  describe ".with_quiesced_threads" do
    it "quiesces known idle background threads before yielding and resumes them afterward" do
      without_message_bus_subscriber do
        defer_was_async = Scheduler::Defer.async
        pool = Scheduler::ThreadPool.new(min_threads: 1, max_threads: 2, idle_time: 30)
        pool_done = Queue.new
        defer_done = Queue.new

        begin
          Scheduler::Defer.async = true
          Scheduler::Defer.later("warm defer") { defer_done << true }
          expect(defer_done.pop(timeout: 5)).to eq(true)

          pool.post { pool_done << true }
          expect(pool_done.pop(timeout: 5)).to eq(true)

          CachedCounting.reset
          CachedCounting.enable
          CachedCounting.ensure_thread!

          fake_logger = FakeLogger.new
          SignalTrapLogger.instance.log(fake_logger, "before quiesce", level: :info)
          wait_for { fake_logger.infos == ["before quiesce"] }

          MessageBus.timer.queue {}

          stray_inside_block = nil
          yielded = false

          result =
            described_class.with_quiesced_threads(
              allowed_thread_names: test_allowed_thread_names,
            ) do
              yielded = true
              stray_inside_block =
                described_class.unexpected_threads(allowed_thread_names: test_allowed_thread_names)
            end

          expect(result).to eq(true)
          expect(yielded).to eq(true)
          expect(stray_inside_block).to be_empty

          pool.post { pool_done << :after }
          expect(pool_done.pop(timeout: 5)).to eq(:after)

          Scheduler::Defer.later("after quiesce") { defer_done << :after }
          expect(defer_done.pop(timeout: 5)).to eq(:after)

          SignalTrapLogger.instance.log(fake_logger, "after quiesce", level: :info)
          wait_for { fake_logger.infos.include?("after quiesce") }
          expect(fake_logger.infos).to include("after quiesce")
        ensure
          pool.shutdown
          pool.wait_for_termination(timeout: 5)
          Scheduler::Defer.stop!
          Scheduler::Defer.async = defer_was_async
          CachedCounting.disable
          CachedCounting.reset
        end
      end
    end

    it "aborts and logs when an unexpected thread is alive" do
      without_message_bus_subscriber do
        started = Queue.new
        release = Queue.new
        stray =
          Thread.new do
            Thread.current.name = "unexpected_plugin_worker"
            started << true
            release.pop
          end

        expect(started.pop(timeout: 5)).to eq(true)

        logger = FakeLogger.new
        yielded = false

        result =
          described_class.with_quiesced_threads(
            logger:,
            allowed_thread_names: test_allowed_thread_names,
          ) { yielded = true }

        expect(result).to eq(false)
        expect(yielded).to eq(false)
        expect(logger.warnings.length).to eq(1)
        expect(logger.warnings.first).to include("unexpected_plugin_worker")
      ensure
        release << true
        stray&.join(5)
      end
    end

    it "permits fork_safe threads and explicitly allowed thread names" do
      without_message_bus_subscriber do
        started = Queue.new
        release = Queue.new

        fork_safe_thread =
          Thread.new do
            Thread.current.thread_variable_set(:fork_safe, true)
            started << true
            release.pop
          end

        allowed_thread =
          Thread.new do
            Thread.current.name = "Pitchfork::Timeout"
            started << true
            release.pop
          end

        2.times { expect(started.pop(timeout: 5)).to eq(true) }

        yielded = false
        result =
          described_class.with_quiesced_threads(allowed_thread_names: test_allowed_thread_names) do
            yielded = true
          end

        expect(result).to eq(true)
        expect(yielded).to eq(true)
      ensure
        2.times { release << true }
        fork_safe_thread&.join(5)
        allowed_thread&.join(5)
      end
    end

    it "aborts when a thread pool has work in flight" do
      without_message_bus_subscriber do
        pool = Scheduler::ThreadPool.new(min_threads: 0, max_threads: 2, idle_time: 30)
        started = Queue.new
        release = Queue.new
        pool.post do
          started << true
          release.pop
        end
        expect(started.pop(timeout: 5)).to eq(true)

        yielded = false
        result =
          described_class.with_quiesced_threads(allowed_thread_names: test_allowed_thread_names) do
            yielded = true
          end

        expect(result).to eq(false)
        expect(yielded).to eq(false)
      ensure
        release << true
        pool.shutdown
        pool.wait_for_termination(timeout: 5)
      end
    end

    it "aborts within timeout when a timer callback is blocked" do
      without_message_bus_subscriber do
        timer = MessageBus::TimerThread.new
        started = Queue.new
        release = Queue.new
        timer.queue do
          started << true
          release.pop
        end
        expect(started.pop(timeout: 5)).to eq(true)

        yielded = false
        result =
          described_class.with_quiesced_threads(
            timeout: 0.05,
            allowed_thread_names: test_allowed_thread_names,
          ) { yielded = true }

        expect(result).to eq(false)
        expect(yielded).to eq(false)
      ensure
        release << true
        timer&.stop
      end
    end

    it "produces a deadlock-free child across a real Process.fork without duplicating parent counts" do
      without_message_bus_subscriber do
        pool = Scheduler::ThreadPool.new(min_threads: 1, max_threads: 2, idle_time: 30)
        pool_done = Queue.new
        pool.post { pool_done << true }
        expect(pool_done.pop(timeout: 5)).to eq(true)

        retained_timer = MessageBus::TimerThread.new

        CachedCounting.reset
        CachedCounting.enable
        CachedCounting.ensure_thread!
        CachedCounting.queue("parent_only", ApplicationRequest)

        reader, writer = IO.pipe

        result =
          described_class.with_quiesced_threads(allowed_thread_names: test_allowed_thread_names) do
            Discourse.close_connections_for_fork

            pid =
              Process.fork do
                reader.close
                described_class.after_fork

                child_queue_empty = CachedCounting.queue_store.empty?

                child_pool_result = Queue.new
                pool.post { child_pool_result << :ok }
                pool_ok = child_pool_result.pop(timeout: 5) == :ok
                pool.shutdown
                pool.wait_for_termination(timeout: 5)

                child_timer_result = Queue.new
                retained_timer.queue { child_timer_result << :timer_ok }
                timer_ok = child_timer_result.pop(timeout: 5) == :timer_ok
                retained_timer.stop

                writer.write(JSON.generate(child_queue_empty:, pool_ok:, timer_ok:))
                writer.close
                exit!(0)
              end

            writer.close
            _, status = Process.waitpid2(pid)
            expect(status.exitstatus).to eq(0)
          end

        expect(result).to eq(true)

        payload = JSON.parse(reader.read)
        reader.close

        expect(payload["child_queue_empty"]).to eq(true)
        expect(payload["pool_ok"]).to eq(true)
        expect(payload["timer_ok"]).to eq(true)

        pool.post { pool_done << :parent_ok }
        expect(pool_done.pop(timeout: 5)).to eq(:parent_ok)
      ensure
        reader&.close if reader && !reader.closed?
        writer&.close if writer && !writer.closed?
        retained_timer&.stop
        pool.shutdown
        pool.wait_for_termination(timeout: 5)
        CachedCounting.disable
        CachedCounting.reset
      end
    end
  end
end
