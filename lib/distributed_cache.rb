# frozen_string_literal: true

require "message_bus/distributed_cache"

class DistributedCache < MessageBus::DistributedCache
  GENERATION_KEY = "__generation__"
  MISSING = Object.new.freeze
  private_constant :GENERATION_KEY, :MISSING

  class TransactionDirtyTracker
    def initialize(cache:, db:)
      @cache = cache
      @db = db
      @settled = false
    end

    def committed!(*)
      if DB.transaction_open?
        ActiveRecord::Base.connection.add_transaction_record(self)
        return
      end

      return if @settled
      @settled = true
      @cache.send(:decrement_transaction_dirty!, @db)
      @cache.clear(after_commit: false)
    end

    def before_committed!(*)
    end

    def rolledback!(*)
      return if @settled
      @settled = true
      @cache.send(:decrement_transaction_dirty!, @db)
    end

    def trigger_transactional_callbacks?
      true
    end
  end
  private_constant :TransactionDirtyTracker

  def initialize(key, manager: nil, namespace: true)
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
    return ActiveRecord::Base.uncached { yield } if transaction_dirty?

    store = hash
    entry = store.fetch(key, MISSING)
    if !entry.equal?(MISSING)
      value, expires_at = entry
      if expires_at.nil? || Process.clock_gettime(Process::CLOCK_MONOTONIC) < expires_at
        return value
      end
    end

    token = (store[GENERATION_KEY] ||= Object.new)
    value = ActiveRecord::Base.uncached { yield }
    if store[GENERATION_KEY].equal?(token)
      expires_at = ttl_seconds ? Process.clock_gettime(Process::CLOCK_MONOTONIC) + ttl_seconds : nil
      store[key] = [value, expires_at]
      store.delete(key) if !store[GENERATION_KEY].equal?(token)
    end
    value
  end

  def clear(after_commit: true)
    if after_commit && !GlobalSetting.skip_db? && DB.transaction_open?
      db = RailsMultisite::ConnectionManagement.current_db
      increment_transaction_dirty!(db)
      ActiveRecord::Base.connection.add_transaction_record(
        TransactionDirtyTracker.new(cache: self, db: db),
      )
    else
      super()
    end
  end

  def clear_local!
    @data.each_value(&:clear) if @namespace
    @data.clear
  end

  def clear_regex(regex)
    hash.keys.select { |k| k =~ regex }.each { |k| delete(k) }
  end

  private

  def transaction_dirty?
    dirty = Thread.current[:distributed_cache_transaction_dirty]
    return false if dirty.nil? || dirty.empty?

    (dirty[[object_id, RailsMultisite::ConnectionManagement.current_db]] || 0) > 0
  end

  def increment_transaction_dirty!(db)
    dirty = (Thread.current[:distributed_cache_transaction_dirty] ||= {})
    dirty_key = [object_id, db]
    dirty[dirty_key] = (dirty[dirty_key] || 0) + 1
  end

  def decrement_transaction_dirty!(db)
    dirty = Thread.current[:distributed_cache_transaction_dirty]
    return if dirty.nil?

    dirty_key = [object_id, db]
    remaining = (dirty[dirty_key] || 0) - 1
    if remaining <= 0
      dirty.delete(dirty_key)
      Thread.current[:distributed_cache_transaction_dirty] = nil if dirty.empty?
    else
      dirty[dirty_key] = remaining
    end
  end
end
