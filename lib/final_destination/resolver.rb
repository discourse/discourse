# frozen_string_literal: true

class FinalDestination::Resolver
  @mutex = Mutex.new
  @available = ConditionVariable.new
  @busy = false

  def self.lookup(addr, timeout: nil)
    deadline = now + (timeout || default_dns_query_timeout)
    acquire(deadline)

    begin
      @result = nil

      @queue ||= Queue.new
      ensure_lookup_thread

      @lookup = addr
      @parent = Thread.current

      # Wakeup the worker thread
      @queue << ""

      # This sleep will be interrupted by the lookup thread
      # if completed within timeout
      sleep [deadline - now, 0].max
      if !@result
        @thread.kill
        @thread.join
        @thread = nil
        if @error
          @error.backtrace.push(*caller)
          raise @error
        else
          raise Timeout::Error
        end
      end
      @result
    ensure
      release
    end
  end

  private

  def self.now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

  def self.acquire(deadline)
    @mutex.synchronize do
      while @busy
        left = deadline - now
        raise Timeout::Error if left <= 0
        @available.wait(@mutex, left)
      end
      @busy = true
    end
  end

  def self.release
    @mutex.synchronize do
      @busy = false
      @available.signal
    end
  end

  def self.default_dns_query_timeout
    if gs = GlobalSetting.dns_query_timeout_secs.presence
      Integer(gs)
    else
      2
    end
  end

  def self.ensure_lookup_thread
    return if @thread&.alive?

    @thread =
      Thread.new do
        while true
          @queue.deq
          @error = nil
          begin
            @result = Addrinfo.getaddrinfo(@lookup, 80, nil, :STREAM).map(&:ip_address)
          rescue => e
            @error = e
          end
          @parent.wakeup
        end
      end
    @thread.name = "final-destination_resolver_thread"
  end
end
