# frozen_string_literal: true

class FinalDestination::Resolver
  @mutex = Mutex.new
  def self.lookup(addr, timeout: nil)
    timeout ||= default_dns_query_timeout

    @mutex.synchronize do
      @result = nil

      @queue ||= Queue.new
      ensure_lookup_thread

      @lookup = addr
      @parent = Thread.current

      # Wakeup the worker thread
      @queue << ""

      # This sleep will be interrupted by the lookup thread
      # if completed within timeout
      sleep timeout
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
    end
  end

  def self.quiesce_for_fork(timeout: 0.2)
    return false if !@mutex.try_lock

    begin
      if @thread&.alive?
        token = Object.new
        @stop_token = token
        @queue << [:stop, token]
        if !@thread.join(timeout)
          @stop_token = nil
          @thread = nil if !@thread.alive?
          return false
        end
        @stop_token = nil
        @thread = nil
      end

      true
    ensure
      @mutex.unlock
    end
  end

  def self.resume_after_fork(forked:)
    return if !forked

    @mutex = Mutex.new
    @queue = nil
    @thread = nil
    @stop_token = nil
    @result = nil
    @error = nil
    @lookup = nil
    @parent = nil
  end

  private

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
          item = @queue.deq
          if item.is_a?(Array) && item[0] == :stop
            break if @stop_token.equal?(item[1])
            next
          end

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
