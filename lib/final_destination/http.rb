# frozen_string_literal: true

class FinalDestination::HTTP < Net::HTTP # rubocop:disable Discourse/UseSafeHttpClient
  # Ruby's Happy Eyeballs implementation will try every IP address at 250ms intervals.
  # Limit the total to avoid DoS via a high-ip-count DNS response.
  MAX_ADDRESSES_PER_FAMILY = 5

  OPEN_TIMEOUT = 5
  READ_TIMEOUT = 5
  WRITE_TIMEOUT = 5

  module DeadlineBufferedIO
    attr_accessor :deadline, :idle_read_timeout, :idle_write_timeout

    def continue_timeout
      timeout = super
      FinalDestination::HTTP.time_left(deadline, timeout) || 0 if timeout
    end

    def eof?
      return false if !@rbuf_empty

      case rv = @io.read_nonblock(Net::BufferedIO::BUFSIZE, @rbuf, exception: false)
      when String
        @rbuf_empty = false
        @rbuf_offset = 0
        false
      when nil
        true
      else
        false
      end
    end

    private

    def rbuf_fill
      tmp = @rbuf_empty ? @rbuf : nil
      loop do
        wait = read_wait
        case rv = @io.read_nonblock(Net::BufferedIO::BUFSIZE, tmp, exception: false)
        when String
          @rbuf_empty = false
          if rv.equal?(tmp)
            @rbuf_offset = 0
          else
            @rbuf << rv
            rv.clear
          end
          return
        when :wait_readable
          @io.to_io.wait_readable(wait) or raise Net::ReadTimeout.new(io)
        when :wait_writable
          @io.to_io.wait_writable(wait) or raise Net::ReadTimeout.new(io)
        when nil
          raise EOFError, "end of file reached"
        end
      end
    end

    def write0(*strs)
      @debug_output << strs.map(&:dump).join if @debug_output
      orig_written_bytes = @written_bytes
      strs.each do |str|
        loop do
          wait = write_wait
          case len = @io.write_nonblock(str, exception: false)
          when Integer
            @written_bytes += len
            break if len == str.bytesize
            str = str.byteslice(len..)
          when :wait_readable
            @io.to_io.wait_readable(wait) or raise Net::WriteTimeout.new(io)
          when :wait_writable
            @io.to_io.wait_writable(wait) or raise Net::WriteTimeout.new(io)
          end
        end
      end
      @written_bytes - orig_written_bytes
    end

    def read_wait
      FinalDestination::HTTP.time_left(deadline, idle_read_timeout) or
        raise Net::ReadTimeout.new(io)
    end

    def write_wait
      FinalDestination::HTTP.time_left(deadline, idle_write_timeout) or
        raise Net::WriteTimeout.new(io)
    end
  end

  module BoundedBody
    attr_accessor :max_body_bytes

    private

    def read_body_0(dest)
      super(BoundedDestination.new(dest, max_body_bytes))
    end
  end

  class BoundedDestination < SimpleDelegator
    def initialize(dest, max_bytes)
      super(dest)
      @max_bytes = max_bytes
      @bytes = 0
    end

    def <<(chunk)
      remaining = @max_bytes - @bytes
      if chunk.bytesize > remaining
        __getobj__ << chunk.byteslice(0, remaining) if remaining > 0
        raise FinalDestination::ResponseTooLarge.new("response body exceeded #{@max_bytes} bytes")
      end
      @bytes += chunk.bytesize
      __getobj__ << chunk
      self
    end
  end

  def self.time_left(deadline, timeout)
    remaining = deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC)
    [timeout, remaining].compact.min if remaining > 0
  end

  attr_writer :total_timeout, :max_body_bytes
  attr_accessor :allow_unverified_tls

  attr_accessor :allow_private_addresses

  def initialize(*args, &block)
    super

    self.open_timeout = OPEN_TIMEOUT
    self.read_timeout = READ_TIMEOUT
    self.write_timeout = WRITE_TIMEOUT
    self.max_retries = 0
    self.ignore_eof = false
  end

  def open_timeout=(seconds)
    super([seconds, OPEN_TIMEOUT].compact.min)
  end

  def read_timeout=(seconds)
    seconds ||= READ_TIMEOUT
    super(FinalDestination.in_request? ? [seconds, READ_TIMEOUT].min : seconds)
  end

  def write_timeout=(seconds)
    super([seconds, WRITE_TIMEOUT].compact.min)
  end

  def continue_timeout=(seconds)
    super(seconds && [seconds, WRITE_TIMEOUT].min)
  end

  def max_retries=(_retries)
    super(0)
  end

  def total_timeout
    limit(:total_timeout, @total_timeout)
  end

  def max_body_bytes
    limit(:max_body_bytes, @max_body_bytes)
  end

  def start
    return super.tap { @deadline = nil } if !block_given?

    begin
      super
    ensure
      @deadline = nil
    end
  end

  def connect
    raise ArgumentError.new("address cannot be nil or empty") if @address.blank?

    if !allow_unverified_tls
      if verify_mode == OpenSSL::SSL::VERIFY_NONE
        raise ArgumentError.new("certificate verification cannot be disabled")
      end
      if verify_hostname == false
        raise ArgumentError.new("hostname verification cannot be disabled")
      end
      raise ArgumentError.new("certificate verification cannot be overridden") if verify_callback
    end

    @deadline ||= new_deadline

    if !@ipaddr
      ips =
        FinalDestination::SSRFDetector.lookup_and_filter_ips(
          @address,
          timeout: time_left(FinalDestination::Resolver.default_dns_query_timeout),
          allow_private: allow_private_addresses,
        )

      if proxy?
        self.ipaddr = ips.first
      else
        @final_destination_token =
          FinalDestination::Connector.encode(@address, capped_addresses(ips))
      end
    end

    connect_with_timeout(time_left(@open_timeout)) { super }
    apply_deadline
  rescue StandardError
    @deadline = nil
    raise
  ensure
    @final_destination_token = nil
  end

  def conn_address
    @final_destination_token || super
  end

  def request(req, body = nil, &block)
    return super if !started?

    begin
      @deadline ||= new_deadline
      apply_deadline

      super(req, body) do |response|
        response.extend(BoundedBody)
        response.max_body_bytes = max_body_bytes
        block&.call(response)
      end
    ensure
      @deadline = nil
    end
  end

  private

  def limit(name, value) = FinalDestination.limit(name, value)

  def new_deadline
    Process.clock_gettime(Process::CLOCK_MONOTONIC) + total_timeout
  end

  def apply_deadline
    @socket.extend(DeadlineBufferedIO)
    @socket.deadline = @deadline
    @socket.idle_read_timeout = read_timeout
    @socket.idle_write_timeout = write_timeout
  end

  def time_left(timeout)
    self.class.time_left(@deadline, timeout) or raise Net::OpenTimeout
  end

  def ssl_socket_connect(socket, timeout)
    super(socket, time_left(timeout))
  end

  def connect_with_timeout(seconds)
    open_timeout_was = @open_timeout
    deadline_was = @deadline
    @open_timeout = seconds
    @deadline = [@deadline, Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds].min
    yield
  ensure
    @open_timeout = open_timeout_was
    @deadline = deadline_was
  end

  def capped_addresses(ips)
    ipv6, ipv4 = ips.partition { |ip| ip.include?(":") }
    ipv6.first(MAX_ADDRESSES_PER_FAMILY) + ipv4.first(MAX_ADDRESSES_PER_FAMILY)
  end
end
