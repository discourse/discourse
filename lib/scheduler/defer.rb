# frozen_string_literal: true
require "weakref"

module Scheduler
  module Deferrable
    DEFAULT_TIMEOUT = 90
    STATS_CACHE_SIZE = 100

    attr_reader :async

    def initialize
      @async = !Rails.env.test?
      @queue = build_queue
      @mutex = Mutex.new
      @stats_mutex = Mutex.new
      @paused = false
      @quiesced = false
      @thread = nil
      @reactor = nil
      @timeout = DEFAULT_TIMEOUT
      @stats = LruRedux::ThreadSafeCache.new(STATS_CACHE_SIZE)
      @finish = false
      @pending_count = 0
    end

    def timeout=(t)
      @mutex.synchronize { @timeout = t }
    end

    def length
      @queue.size
    end

    def stats
      @stats_mutex.synchronize { @stats.to_a }
    end

    def pause
      @mutex.synchronize { @paused = true }
      stop!
    end

    def resume
      @mutex.synchronize do
        @paused = false
        start_thread_locked if @async && !@quiesced && !@queue.empty?
      end
    end

    # for test and sidekiq
    def async=(val)
      @async = val
    end

    def later(
      desc = nil,
      db = RailsMultisite::ConnectionManagement.current_db,
      force: true,
      current_user: nil,
      &blk
    )
      @stats_mutex.synchronize do
        stats = (@stats[desc] ||= { queued: 0, finished: 0, duration: 0, errors: 0 })
        stats[:queued] += 1
      end

      if @async
        @mutex.synchronize do
          @queue.push({ site: db, user: current_user, db: db, job: blk, desc: desc }, force: force)
          @pending_count += 1
          start_thread_locked if !@paused && !@quiesced
        end
      else
        blk.call
      end
    end

    def stop!(finish_work: false)
      thread = nil
      reactor = nil

      @mutex.synchronize do
        thread = @thread
        reactor = @reactor

        if finish_work && thread&.alive?
          @finish = true
          @queue.push({ finish: true }, force: true)
        else
          @thread = nil
          @reactor = nil
        end
      end

      if finish_work && thread&.alive?
        thread.join
        @mutex.synchronize do
          @thread = nil if @thread.equal?(thread)
          @reactor = nil if @reactor.equal?(reactor)
          @finish = false
        end
      elsif thread&.alive?
        thread.kill
        thread.join
      end

      reactor&.stop
    end

    def quiesce_for_fork(timeout: 0.2)
      thread = nil
      reactor = nil

      @mutex.synchronize do
        return false if @pending_count > 0 || !@queue.empty?

        @quiesced = true
        @finish = true
        thread = @thread
        reactor = @reactor
        @thread = nil
        @reactor = nil

        @queue.push({ finish: true }, force: true) if thread&.alive?
      end

      if thread&.alive? && !thread.join(timeout)
        @mutex.synchronize do
          @thread = thread if thread.alive?
          @reactor = reactor
          @quiesced = false
          @finish = false
        end
        return false
      end

      reactor&.stop

      @mutex.synchronize do
        if @pending_count > 0 || !@queue.empty?
          @quiesced = false
          @finish = false
          start_thread_locked if @async && !@paused
          return false
        end
      end

      true
    end

    def resume_after_fork(forked:)
      if forked
        @mutex = Mutex.new
        @stats_mutex = Mutex.new
        @queue = build_queue
        @pending_count = 0
        @thread = nil
        @reactor = nil
        @paused = false
        @quiesced = false
        @finish = false
      else
        @mutex.synchronize do
          @quiesced = false
          @finish = false
          start_thread_locked if @async && !@paused && (@pending_count > 0 || !@queue.empty?)
        end
      end
    end

    # test only
    def stopped?
      !@thread&.alive?
    end

    def do_all_work
      do_work(non_block = true) while !@queue.empty?
    end

    # For tests: runs blocks passed to #later after the yielded block returns,
    # rather than during.
    def capture_later
      captured = []
      define_singleton_method(:later) { |*, **, &blk| captured << blk }
      yield
      captured.shift.call until captured.empty?
    ensure
      singleton_class.remove_method(:later)
    end

    private

    def build_queue
      WorkQueue::ThreadSafeWrapper.new(
        WorkQueue::FairQueue.new(:site, 500) do
          WorkQueue::FairQueue.new(:user, 100) { WorkQueue::BoundedQueue.new(50) }
        end,
      )
    end

    def start_thread_locked
      @reactor ||= MessageBus::TimerThread.new
      return if @thread&.alive?

      @finish = false
      @thread =
        Thread.new do
          Thread.current.name = "scheduler_defer"
          Thread.current.abort_on_exception = true if Rails.env.test?
          do_work while !@finish || (!@paused && !@quiesced && !@queue.empty?)
        end
    end

    # using non_block to match Ruby #deq
    def do_work(non_block = false)
      item = @queue.shift(block: !non_block)
      return if !item

      db, job, desc, finish = item.values_at(:db, :job, :desc, :finish)

      return if finish

      ran_job = true
      start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      db ||= RailsMultisite::ConnectionManagement::DEFAULT

      RailsMultisite::ConnectionManagement.with_connection(db) do
        warning_job =
          @reactor.queue(@timeout) do
            Rails.logger.error "'#{desc}' is still running after #{@timeout} seconds on db #{db}, this process may need to be restarted!"
          end if !non_block
        job.call
      rescue => ex
        @stats_mutex.synchronize do
          stats = @stats[desc]
          stats[:errors] += 1 if stats
        end
        Discourse.handle_job_exception(ex, message: "Running deferred code '#{desc}'")
      ensure
        warning_job&.cancel
      end
    rescue => ex
      Discourse.handle_job_exception(ex, message: "Processing deferred code queue")
    ensure
      if ActiveRecord::Base.connection&.verify!
        ActiveRecord::Base.connection_handler.clear_active_connections!
      end
      if start
        @stats_mutex.synchronize do
          stats = @stats[desc]
          if stats
            stats[:finished] += 1
            stats[:duration] += Process.clock_gettime(Process::CLOCK_MONOTONIC) - start
          end
        end
      end
      @mutex.synchronize { @pending_count -= 1 if @pending_count > 0 } if ran_job
    end
  end

  class Defer
    extend Deferrable
    initialize
  end
end
