# frozen_string_literal: true

class FinalDestination::HTTP < Net::HTTP
  # Ruby's Happy Eyeballs implementation will try every IP address at 250ms intervals.
  # Limit the total to avoid DoS via a high-ip-count DNS response.
  MAX_ADDRESSES_PER_FAMILY = 5

  # Bounds reads by wall-clock time. read_timeout alone resets on every received
  # byte, so a peer trickling its response could otherwise hold the caller indefinitely.
  module DeadlineBufferedIO
<<<<<<< refs/backport/target
    attr_accessor :deadline
=======
    attr_accessor :deadline, :idle_read_timeout, :idle_write_timeout

    def self.extended(buffer)
      buffer.io.singleton_class.prepend(DeadlineSocket)
      buffer.io.http_buffer = buffer
    end

    def refresh_read_timeout
      self.read_timeout = remaining(idle_read_timeout) || raise(Net::ReadTimeout.new(io))
    end

    def refresh_write_timeout
      self.write_timeout = remaining(idle_write_timeout) || raise(Net::WriteTimeout.new(io))
    end

    def remaining(timeout)
      FinalDestination::HTTP.time_left(deadline, timeout)
    end

    def continue_timeout
      timeout = super
      remaining(timeout) || 0 if timeout
    end

    def checking_eof? = @checking_eof

    # Net::HTTP probes reused connections. Keep any bytes we read in Ruby's
    # buffer and never wait for another TLS record during the probe.
    def eof?
      @checking_eof = true
      rbuf_fill if rbuf_size.zero?
      false
    rescue IO::WaitReadable, IO::WaitWritable
      false
    rescue EOFError
      true
    ensure
      @checking_eof = false
    end
  end

  module BoundedBufferedIO
    attr_writer :bytes_left

    private

    def rbuf_fill
      buffered = rbuf_size
      super
      @bytes_left -= rbuf_size - buffered
      if @bytes_left < 0
        raise FinalDestination::ResponseTooLarge.new("response exceeded its byte limit")
      end
    end
  end

  module BoundedBody
    attr_accessor :max_body_bytes
>>>>>>> refs/backport/source

    private

    def rbuf_fill
      remaining = deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC)
      raise Net::ReadTimeout.new(io) if remaining <= 0
      self.read_timeout = remaining if read_timeout.nil? || read_timeout > remaining
      super
    end
  end

  # Maximum seconds a request may spend reading the response once connected, on top
  # of open_timeout. Unset by default.
  attr_accessor :total_timeout

  def connect
    raise ArgumentError.new("address cannot be nil or empty") if @address.blank?

    if !@ipaddr
      ips =
        FinalDestination::SSRFDetector.lookup_and_filter_ips(@address, timeout: @connect_timeout)

      if proxy?
        self.ipaddr = ips.first
      else
        @final_destination_token =
          FinalDestination::Connector.encode(@address, capped_addresses(ips))
      end
    end

<<<<<<< refs/backport/target
    super
    apply_total_timeout
=======
    connect_with_timeout(time_left(@open_timeout)) { super }
    @socket.extend(DeadlineBufferedIO, BoundedBufferedIO)
    apply_limits
  rescue StandardError
    @deadline = nil
    raise
>>>>>>> refs/backport/source
  ensure
    @final_destination_token = nil
  end

  def conn_address
    @final_destination_token || super
  end

<<<<<<< refs/backport/target
=======
  def request(req, body = nil, &block)
    return super if !started?

    @deadline ||= new_deadline
    apply_limits

    super(req, body) do |response|
      response.extend(BoundedBody)
      response.max_body_bytes = max_body_bytes
      block&.call(response)
    end
  ensure
    @deadline = nil
  end

>>>>>>> refs/backport/source
  private

  def apply_total_timeout
    return if total_timeout.nil?

<<<<<<< refs/backport/target
    @socket.extend(DeadlineBufferedIO)
    @socket.deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + total_timeout
=======
  def new_deadline
    Process.clock_gettime(Process::CLOCK_MONOTONIC) + total_timeout
  end

  def apply_limits
    @socket.deadline = @deadline
    @socket.idle_read_timeout = read_timeout
    @socket.idle_write_timeout = write_timeout
    @socket.bytes_left = Net::HTTPResponse::MAX_RESPONSE_HEADER_LENGTH + 2 * max_body_bytes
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
>>>>>>> refs/backport/source
  end

  def capped_addresses(ips)
    ipv6, ipv4 = ips.partition { |ip| ip.include?(":") }
    ipv6.first(MAX_ADDRESSES_PER_FAMILY) + ipv4.first(MAX_ADDRESSES_PER_FAMILY)
  end
end
