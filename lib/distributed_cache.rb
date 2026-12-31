# frozen_string_literal: true

require "message_bus/distributed_cache"

class DistributedCache < MessageBus::DistributedCache
  BUCKET_KEY = "__local_bucket__"
  MISSING = Object.new.freeze
  private_constant :BUCKET_KEY, :MISSING

  class TransactionDirtyTracker
    attr_reader :connection, :db, :transaction, :transaction_manager

    def initialize(cache:, connection:, db:, transaction:)
      @cache = cache
      @connection = connection
      @owner = connection.owner
      @pool = connection.pool
      @transaction_manager = connection.transaction_manager
      @db = db
      @transaction = transaction
      @settled = false
    end

    def open?
      return false if @settled
      return false if !@owner&.alive? || !@connection.owner.equal?(@owner)
      return false if !@connection.transaction_open? || @pool.discarded?
      return false if !@connection.pool.equal?(@pool)
      return false if !@connection.transaction_manager.equal?(@transaction_manager)
      return true if @transaction.open?

      @transaction.state&.committed? || false
    end

    def rebind!(transaction)
      @transaction = transaction
    end

    def mark_settled!
      @settled = true
    end

    def committed!(*)
      return if @settled
      if DB.transaction_open? && @connection.transaction_open?
        @cache.send(
          :rebind_dirty_transaction!,
          tracker: self,
          transaction: @connection.current_transaction,
        )
        return
      end

      @settled = true
      @cache.send(:untrack_dirty_transaction!, tracker: self)
      @cache.clear(after_commit: false)
    end

    def before_committed!(*)
    end

    def rolledback!(*)
      return if @settled
      @settled = true
      @cache.send(:untrack_dirty_transaction!, tracker: self)
    end

    def trigger_transactional_callbacks?
      true
    end
  end
  private_constant :TransactionDirtyTracker

  def initialize(key, manager: nil, namespace: true)
    @dirty_mutex = Mutex.new
    @dirty_transactions = {}
    super(key, manager: manager, namespace: namespace, app_version: Discourse.git_version)
  end

  # Defer setting of the key in the cache for performance critical path to avoid
  # waiting on MessageBus to publish the message which involves writing to Redis.
  def defer_set(k, v)
    Scheduler::Defer.later("#{@key}_set") { self[k] = v }
  end

  def defer_get_set(k, &block)
    raise TypeError if !Rails.env.production? && !k.is_a?(String)

    return self[k] if hash.key? k
    value = block.call
    defer_set(k, value)
    value
  end

  def defer_get_set_bulk(ks, key_blk, &blk)
    found_keys, missing_keys = ks.partition { |k| hash.key?(key_blk.call(k)) }
    found_hash = found_keys.map { |key| [key, self[key_blk.call(key)]] }.to_h

    if missing_keys.present?
      missing_values = blk.call(missing_keys.freeze)
      missing_hash = missing_keys.zip(missing_values).to_h

      Scheduler::Defer.later("#{@key}_bulk_set") do
        missing_hash.each { |key, value| self[key_blk.call(key)] = value }
      end

      ks.zip(missing_hash.merge(found_hash).values_at(*ks)).to_h
    else
      found_hash
    end
  end

  def fetch_local(key, ttl_seconds: nil)
    key = key.to_s if Symbol === key
    return ActiveRecord::Base.uncached { yield } if transaction_dirty?

    store = hash
    bucket = (store[BUCKET_KEY] ||= {})
    entry = bucket.fetch(key, MISSING)
    if !entry.equal?(MISSING)
      value, expires_at = entry
      if expires_at.nil? || Process.clock_gettime(Process::CLOCK_MONOTONIC) < expires_at
        return value
      end
    end

    value = ActiveRecord::Base.uncached { yield }
    return value if transaction_dirty?

    expires_at = ttl_seconds ? Process.clock_gettime(Process::CLOCK_MONOTONIC) + ttl_seconds : nil
    bucket[key] = [value, expires_at]
    value
  end

  def clear(after_commit: true)
    if after_commit && !GlobalSetting.skip_db? && DB.transaction_open? &&
         ActiveRecord::Base.connection.transaction_open?
      connection = ActiveRecord::Base.connection
      transaction = connection.current_transaction
      db = RailsMultisite::ConnectionManagement.current_db
      track_dirty_transaction!(connection:, db:, transaction:)
    else
      super()
    end
  end

  def clear_local!
    @data.values.each(&:clear)
    @data.clear
  end

  def clear_regex(regex)
    hash.keys.select { |k| k =~ regex }.each { |k| delete(k) }
  end

  private

  def transaction_dirty?
    return false if @dirty_transactions.empty?

    connection = ActiveRecord::Base.connection_pool.active_connection
    dirty_key =
      if connection
        [connection.transaction_manager.object_id, RailsMultisite::ConnectionManagement.current_db]
      end

    @dirty_mutex.synchronize do
      prune_dirty_transactions!
      dirty_key ? @dirty_transactions.key?(dirty_key) : false
    end
  end

  def track_dirty_transaction!(connection:, db:, transaction:)
    dirty_key = [connection.transaction_manager.object_id, db]
    tracker = nil

    @dirty_mutex.synchronize do
      prune_dirty_transactions!
      return if @dirty_transactions.key?(dirty_key)

      tracker = TransactionDirtyTracker.new(cache: self, connection:, db:, transaction:)
      @dirty_transactions[dirty_key] = tracker
    end

    connection.add_transaction_record(tracker)
  end

  def rebind_dirty_transaction!(tracker:, transaction:)
    dirty_key = [tracker.transaction_manager.object_id, tracker.db]
    rebind = false

    @dirty_mutex.synchronize do
      existing = @dirty_transactions[dirty_key]
      if existing && !existing.equal?(tracker) && existing.open?
        tracker.mark_settled!
      else
        tracker.rebind!(transaction)
        @dirty_transactions[dirty_key] = tracker
        rebind = true
      end
    end

    tracker.connection.add_transaction_record(tracker) if rebind
  end

  def untrack_dirty_transaction!(tracker:)
    dirty_key = [tracker.transaction_manager.object_id, tracker.db]
    @dirty_mutex.synchronize do
      @dirty_transactions.delete(dirty_key) if @dirty_transactions[dirty_key].equal?(tracker)
    end
  end

  def prune_dirty_transactions!
    @dirty_transactions.keep_if { |_key, tracker| tracker.open? }
  end
end
