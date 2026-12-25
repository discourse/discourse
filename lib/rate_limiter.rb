# frozen_string_literal: true

# A redis backed rate limiter.
class RateLimiter
  attr_reader :max, :secs, :user, :key, :error_code

  def self.key_prefix
    "l-rate-limit3:"
  end

  def self.disable
    @disabled = true
  end

  def self.enable
    @disabled = false
  end

  disable if Rails.env.profile?

  # We don't observe rate limits in test mode
  def self.disabled?
    @disabled
  end

  def self.clear_all_global!
    Discourse
      .redis
      .without_namespace
      .keys("GLOBAL::#{key_prefix}*")
      .each { |k| Discourse.redis.without_namespace.del k }
  end

  def build_key(type)
    "#{RateLimiter.key_prefix}:#{@user && @user.id}:#{type}"
  end

  def initialize(
    user,
    type,
    max,
    secs,
    global: false,
    aggressive: false,
    error_code: nil,
    apply_limit_to_staff: false,
    staff_limit: { max: nil, secs: nil }
  )
    @user = user
    @type = type
    @key = build_key(type)
    @max = max
    @secs = secs.to_i
    @global = global
    @aggressive = aggressive
    @error_code = error_code
    @apply_limit_to_staff = apply_limit_to_staff
    @staff_limit = staff_limit

    # override the default values if staff user, and staff specific max is passed
    if @user&.staff? && !@apply_limit_to_staff && @staff_limit[:max].present?
      @max = @staff_limit[:max]
      @secs = @staff_limit[:secs].to_i
    end
  end

  def clear!
    redis.del(prefixed_key)
  end

  def can_perform?
    rate_unlimited? || is_under_limit?
  end

  def seconds_to_wait(now = Time.now.to_i)
    @secs - age_of_oldest(now)
  end

  # reloader friendly
  PERFORM_LUA = DiscourseRedis::EvalHelper.new <<~LUA unless defined?(PERFORM_LUA)
      local now = tonumber(ARGV[1])
      local secs = tonumber(ARGV[2])
      local max = tonumber(ARGV[3])

      local key = KEYS[1]


      if ((tonumber(redis.call("LLEN", key)) < max) or
          (now - tonumber(redis.call("LRANGE", key, -1, -1)[1])) >= secs) then
        redis.call("LPUSH", key, now)
        redis.call("LTRIM", key, 0, max - 1)
        redis.call("EXPIRE", key, secs * 2)

        return 1
      else
        return 0
      end
    LUA

  unless defined?(PERFORM_LUA_AGGRESSIVE)
    PERFORM_LUA_AGGRESSIVE = DiscourseRedis::EvalHelper.new <<~LUA
      local now = tonumber(ARGV[1])
      local secs = tonumber(ARGV[2])
      local max = tonumber(ARGV[3])

      local key = KEYS[1]

      local return_val = 0

      if ((tonumber(redis.call("LLEN", key)) < max) or
          (now - tonumber(redis.call("LRANGE", key, -1, -1)[1])) >= secs) then
        return_val = 1
      else
        return_val = 0
      end

      redis.call("LPUSH", key, now)
      redis.call("LTRIM", key, 0, max - 1)
      redis.call("EXPIRE", key, secs * 2)

      return return_val
    LUA
  end

  PERFORM_BATCH_LUA = DiscourseRedis::EvalHelper.new <<~LUA unless defined?(PERFORM_BATCH_LUA)
    local now = tonumber(ARGV[1])
    local count = tonumber(ARGV[2])

    -- Check every limit before changing any quota.
    for i, key in ipairs(KEYS) do
      local max = tonumber(ARGV[i * 2 + 1])
      local secs = tonumber(ARGV[i * 2 + 2])

      if count > max then
        return {i, secs}
      end

      local blocked = redis.call("LINDEX", key, max - count)

      if blocked then
        local wait = secs - (now - tonumber(blocked))

        if wait > 0 then
          return {i, wait}
        end
      end
    end

    -- All limits have room: reserve the complete batch atomically.
    for i, key in ipairs(KEYS) do
      local max = tonumber(ARGV[i * 2 + 1])
      local secs = tonumber(ARGV[i * 2 + 2])

      for j = 1, count do
        redis.call("LPUSH", key, now)
      end

      redis.call("LTRIM", key, 0, max - 1)
      redis.call("EXPIRE", key, secs * 2)
    end

    return {0, 0}
  LUA

  # Reserve the same number of operations against multiple non-aggressive
  # rate limiters without consuming quota when any limit rejects the batch.
  def performed_batch!(count, *other_limiters)
    unless count.is_a?(Integer) && count >= 0
      raise ArgumentError, "Expected a nonnegative integer count"
    end
    return true if count.zero?

    limiters = [self, *other_limiters].reject { |limiter| limiter.rate_unlimited? }
    return true if limiters.empty?

    if limiters.any? { |limiter| limiter.aggressive }
      raise ArgumentError, "Batch reservations do not support aggressive rate limiting"
    end

    keys = limiters.map { |limiter| limiter.prefixed_key }
    raise ArgumentError, "Duplicate batch rate limiters" unless keys.uniq == keys

    now = Time.now.to_i
    args = [now, count, *limiters.flat_map { |limiter| [limiter.max || 0, limiter.secs] }]

    index, wait = PERFORM_BATCH_LUA.eval(redis, keys, args)

    if index > 0
      limiter = limiters[index - 1]
      raise RateLimiter::LimitExceeded.new(wait, limiter.type, limiter.error_code)
    end

    true
  rescue Redis::ReadOnlyError
    # Match the existing rate limiter's read-only Redis handling.
  end

  def performed!(raise_error: true)
    return true if rate_unlimited?
    now = Time.now.to_i
    if ((@max || 0) <= 0) || rate_limiter_allowed?(now)
      raise RateLimiter::LimitExceeded.new(seconds_to_wait(now), @type, @error_code) if raise_error
      false
    else
      true
    end
  rescue Redis::ReadOnlyError
    # TODO,switch to in-memory rate limiter
  end

  def rollback!
    return if RateLimiter.disabled?
    redis.lpop(prefixed_key)
  rescue Redis::ReadOnlyError
    # TODO,switch to in-memory rate limiter
  end

  def remaining
    return @max if @user && @user.staff?

    arr = redis.lrange(prefixed_key, 0, @max) || []
    t0 = Time.now.to_i
    arr.reject! { |a| (t0 - a.to_i) > @secs }
    @max - arr.size
  end

  private

  def rate_limiter_allowed?(now)
    eval_helper = @aggressive ? PERFORM_LUA_AGGRESSIVE : PERFORM_LUA

    eval_helper.eval(redis, [prefixed_key], [now, @secs, @max]) == 0
  end

  def redis
    Discourse.redis.without_namespace
  end

  def age_of_oldest(now)
    # age of oldest event in buffer, in seconds
    now - redis.lrange(prefixed_key, -1, -1).first.to_i
  end

  def is_under_limit?
    now = Time.now.to_i

    # number of events in buffer less than max allowed? OR
    (redis.llen(prefixed_key) < @max) ||
      # age bigger than sliding window size?
      (age_of_oldest(now) >= @secs)
  end

  protected

  attr_reader :type, :aggressive

  def prefixed_key
    if @global
      "GLOBAL::#{key}"
    else
      Discourse.redis.namespace_key(key)
    end
  end

  def rate_unlimited?
    !!(
      RateLimiter.disabled? || (@user&.staff? && !@apply_limit_to_staff && @staff_limit[:max].nil?)
    )
  end
end
