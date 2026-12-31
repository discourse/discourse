# frozen_string_literal: true

require "message_bus/distributed_cache"

class DistributedCache < MessageBus::DistributedCache
  BUCKET_KEY = "__local_bucket__"
  MISSING = Object.new.freeze
  private_constant :BUCKET_KEY, :MISSING

  class TransactionDirtyTracker
    def initialize(cache:, connection:, db:, transaction:)
      @cache = cache
      @connection = connection
      @db = db
      @transaction = transaction
      @settled = false
    end

    def open?
      return false if @settled
      return false if !@connection.in_use? || !@connection.transaction_open?
      return true if @transaction.open?

      @transaction.state.committed? && !@transaction.state.fully_committed? &&
        !@transaction.state.rolledback?
    end

    def committed!(*)
      return if @settled
      if DB.transaction_open?
        @transaction = @connection.current_transaction
        @connection.add_transaction_record(self)
        return
      end

      @settled = true
      @cache.send(:untrack_dirty_transaction!, connection: @connection, db: @db, tracker: self)
      @cache.clear(after_commit: false)
    end

    def before_committed!(*)
    end

    def rolledback!(*)
      return if @settled
      @settled = true
      @cache.send(:untrack_dirty_transaction!, connection: @connection, db: @db, tracker: self)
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
    if after_commit && !GlobalSetting.skip_db? && DB.transaction_open?
      connection = ActiveRecord::Base.connection
      db = RailsMultisite::ConnectionManagement.current_db
      tracker =
        TransactionDirtyTracker.new(
          cache: self,
          connection: connection,
          db: db,
          transaction: connection.current_transaction,
        )
      connection.add_transaction_record(tracker)
      track_dirty_transaction!(connection: connection, db: db, tracker: tracker)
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
      connection ? [connection.object_id, RailsMultisite::ConnectionManagement.current_db] : nil

    @dirty_mutex.synchronize do
      prune_dirty_transactions!
      dirty_key ? @dirty_transactions.key?(dirty_key) : false
    end
  end

  def track_dirty_transaction!(connection:, db:, tracker:)
    dirty_key = [connection.object_id, db]
    @dirty_mutex.synchronize do
      prune_dirty_transactions!
      (@dirty_transactions[dirty_key] ||= []) << tracker
    end
  end

  def untrack_dirty_transaction!(connection:, db:, tracker:)
    dirty_key = [connection.object_id, db]
    @dirty_mutex.synchronize do
      trackers = @dirty_transactions[dirty_key]
      return if trackers.nil?

      trackers.delete(tracker)
      @dirty_transactions.delete(dirty_key) if trackers.empty?
    end
  end

  def prune_dirty_transactions!
    @dirty_transactions.delete_if do |_key, trackers|
      trackers.keep_if(&:open?)
      trackers.empty?
    end
  end
end
