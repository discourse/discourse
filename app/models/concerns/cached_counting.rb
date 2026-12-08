# frozen_string_literal: true

module CachedCounting
  extend ActiveSupport::Concern

  LUA_HGET_DEL = DiscourseRedis::EvalHelper.new <<~LUA
    local result = redis.call("HGET", KEYS[1], KEYS[2])
    redis.call("HDEL", KEYS[1], KEYS[2])

    return result
  LUA

  SLEEP_SECONDS = 1
  FLUSH_DB_ITERATIONS = 60

  def self.mutex
    @mutex ||= Mutex.new
  end

  def self.queue_store
    @queue ||= Queue.new
  end

  def self.disable
    @enabled = false
    thread = mutex.synchronize { @thread }
    if thread&.alive?
      wakeup_thread(thread)
      thread.join
    end
  end

  def self.enabled?
    @enabled != false
  end

  def self.enable
    @enabled = true
  end

  def self.reset
    @last_ensure_thread = nil
    @paused = false
    clear_queue!
    clear_flush_to_db_lock!
  end

  ENSURE_THREAD_COOLDOWN_SECONDS = 5

  def self.ensure_thread!
    return if !enabled? || @paused

    mutex.synchronize do
      return if @paused

      now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      delta = @last_ensure_thread && (now - @last_ensure_thread)

      if delta && delta < ENSURE_THREAD_COOLDOWN_SECONDS
        # creating threads can be very expensive and bog down a process
        return
      end

      @last_ensure_thread = now

      @thread = nil if !@thread&.alive?
      @thread ||=
        Thread.new do
          Thread.current.name = "cached_counting"
          thread_loop
        end
    end
  end

  def self.quiesce_for_fork(timeout: 0.2)
    thread =
      mutex.synchronize do
        @paused = true
        @thread
      end

    if thread&.alive?
      wakeup_thread(thread)

      if !thread.join(timeout)
        mutex.synchronize { @paused = false }
        return false
      end
    end

    mutex.synchronize { @thread = nil if @thread.equal?(thread) }
    true
  end

  def self.resume_after_fork(forked:)
    if forked
      @mutex = Mutex.new
      @queue = Queue.new
      @thread = nil
      @last_ensure_thread = nil
      @paused = false
      @flush = false
    else
      has_queued =
        mutex.synchronize do
          @paused = false
          @last_ensure_thread = nil
          !queue_store.empty?
        end

      ensure_thread! if enabled? && has_queued
    end
  end

  def self.stop_and_flush(deadline: nil)
    thread =
      mutex.synchronize do
        @enabled = false
        @thread
      end

    if thread&.alive?
      wakeup_thread(thread)

      if deadline
        remaining = deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC)
        return false if remaining <= 0 || !thread.join(remaining)
      else
        thread.join
      end
    end

    mutex.synchronize { @thread = nil if @thread.equal?(thread) }

    flush_in_memory
    flush_to_db(deadline:)
    true
  end

  def self.thread_loop
    iterations = 0
    while true
      break if !enabled? || @paused

      sleep SLEEP_SECONDS
      break if @paused

      flush_in_memory
      if (iterations >= FLUSH_DB_ITERATIONS) || @flush
        iterations = 0
        begin
          flush_to_db
        ensure
          # callers of .flush wait on this flag, don't leave them spinning if the flush raises
          @flush = false
        end
      end
      iterations += 1
    end
  rescue => ex
    if Redis::ReadOnlyError === ex
      # do not warn for Redis readonly mode
    elsif PG::ReadOnlySqlTransaction === ex
      # do not warn for PG readonly mode
    else
      Discourse.warn_exception(ex, message: "Unexpected error while processing cached counts")
    end
  end

  def self.flush
    thread = mutex.synchronize { @thread }
    if thread&.alive?
      @flush = true
      wakeup_thread(thread)
      sleep 0.001 while @flush && thread.alive?
    end

    if @flush || !thread&.alive?
      flush_in_memory
      flush_to_db
      @flush = false
    end
  end

  def self.wakeup_thread(thread)
    thread.wakeup
  rescue ThreadError
  end
  private_class_method :wakeup_thread

  def self.deadline_exceeded?(deadline)
    deadline && Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline
  end
  private_class_method :deadline_exceeded?

  COUNTER_REDIS_HASH = "CounterCacheHash"

  def self.flush_in_memory
    counts = nil
    loop do
      key, klass, db, time = queue_store.deq(true)
      _redis_key = "#{klass},#{db},#{time.strftime("%Y%m%d")},#{key}"
      counts ||= Hash.new(0)
      counts[_redis_key] += 1
    rescue ThreadError
      break
    end

    if counts
      Discourse.redis.without_namespace.pipelined do |pipeline|
        counts.each { |redis_key, count| pipeline.hincrby(COUNTER_REDIS_HASH, redis_key, count) }
      end
    end
  end

  DB_FLUSH_COOLDOWN_SECONDS = 60
  DB_COOLDOWN_KEY = "cached_counting_cooldown"

  def self.flush_to_db(deadline: nil)
    return if deadline_exceeded?(deadline)

    redis = Discourse.redis.without_namespace
    with_flush_to_db_lock(redis, deadline:) do
      if allowed_to_flush_to_db?
        redis
          .hkeys(COUNTER_REDIS_HASH)
          .each do |key|
            break if deadline_exceeded?(deadline)

            val = LUA_HGET_DEL.eval(redis, [COUNTER_REDIS_HASH, key]).to_i

            # unlikely (protected by mutex), but protect just in case
            # could be a race condition in test
            if val > 0
              klass_name, db, date, local_key = key.split(",", 4)

              # the site may have been deleted since the count was recorded
              next if !RailsMultisite::ConnectionManagement.has_db?(db)

              date = Date.strptime(date, "%Y%m%d")
              klass = Module.const_get(klass_name)

              RailsMultisite::ConnectionManagement.with_connection(db) do
                klass.write_cache!(local_key, val, date)
              end
            end
          end
      end
    end
  end

  def self.with_flush_to_db_lock(redis, deadline:)
    if deadline.nil?
      DistributedMutex.synchronize("flush_counters_to_db", redis: redis, validity: 5.minutes) do
        yield
      end
      return
    end

    expire_time =
      DistributedMutex::LOCK_SCRIPT.eval(redis, ["flush_counters_to_db"], [5.minutes.to_i])
    return if !expire_time

    begin
      yield
    ensure
      DistributedMutex::UNLOCK_SCRIPT.eval(redis, ["flush_counters_to_db"], [expire_time.to_s])
    end
  end
  private_class_method :with_flush_to_db_lock

  def self.clear_flush_to_db_lock!
    Discourse.redis.without_namespace.del(DB_COOLDOWN_KEY)
  end

  def self.flush_to_db_lock_ttl
    Discourse.redis.without_namespace.ttl(DB_COOLDOWN_KEY)
  end

  def self.allowed_to_flush_to_db?
    Discourse.redis.without_namespace.set(
      DB_COOLDOWN_KEY,
      "1",
      ex: DB_FLUSH_COOLDOWN_SECONDS,
      nx: true,
    )
  end

  def self.queue(key, klass)
    queue_store.push([key, klass, RailsMultisite::ConnectionManagement.current_db, Time.now.utc])
  end

  def self.clear_queue!
    queue_store.clear
    redis = Discourse.redis.without_namespace
    redis.del(COUNTER_REDIS_HASH)
  end

  class_methods do
    if Rails.env.test?
      # perform increment is a risky call in test,
      # it shifts stuff to background threads and leaks
      # data in the DB
      # Require caller is deliberate if they want that
      #
      # Splitting implementation to avoid any perf impact
      # given this is a method that is called a lot
      def perform_increment!(key, async: false)
        if async
          CachedCounting.ensure_thread!
          CachedCounting.queue(key, self)
        else
          CachedCounting.queue(key, self)
          CachedCounting.clear_flush_to_db_lock!
          CachedCounting.flush_in_memory
          CachedCounting.flush_to_db
        end
      end
    else
      def perform_increment!(key)
        CachedCounting.ensure_thread!
        CachedCounting.queue(key, self)
      end
    end

    def write_cache!(key, count, date)
      raise NotImplementedError
    end
  end
end
