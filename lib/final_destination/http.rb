# frozen_string_literal: true

class FinalDestination::HTTP < Net::HTTP # rubocop:disable Discourse/UseSafeHttpClient
  # Ruby's Happy Eyeballs implementation will try every IP address at 250ms intervals.
  # Limit the total to avoid DoS via a high-ip-count DNS response.
  MAX_ADDRESSES_PER_FAMILY = 5

  OPEN_TIMEOUT = 5
  READ_TIMEOUT = 5
  WRITE_TIMEOUT = 5
  REQUEST_TIMEOUT = 5
  BACKGROUND_TIMEOUT = 10
  MAX_BODY_BYTES = 5.megabytes

  # Net::BufferedIO checks its timeouts only when the socket would block.
  # Refresh them on every attempt, including partial reads and writes.
  module DeadlineSocket
    attr_writer :http_buffer

    def read_nonblock(*args, exception: true)
      return super(*args, exception: true) if @http_buffer.checking_eof?

      @http_buffer.refresh_read_timeout
      super
    end

    def write_nonblock(...)
      @http_buffer.refresh_write_timeout
      super
    end
  end

  module DeadlineBufferedIO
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
  attr_accessor :allow_custom_ports
  attr_accessor :allow_ip_addresses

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
    super(limit(seconds, READ_TIMEOUT))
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
    limit(@total_timeout, BACKGROUND_TIMEOUT, web_limit: REQUEST_TIMEOUT)
  end

  def max_body_bytes
    limit(@max_body_bytes, MAX_BODY_BYTES)
  end

  def start
    super
  ensure
    @deadline = nil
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

    validate_connection_uri!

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
    @socket.extend(DeadlineBufferedIO)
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
    validate_url_policy!(req)
    return super if !started?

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

  private

  def limit(value, default, web_limit: default)
    if Thread.current[Middleware::ProcessingRequest::PROCESSING_REQUEST_THREAD_KEY]
      [value, web_limit].compact.min
    else
      value || default
    end
  end

  def new_deadline
    Process.clock_gettime(Process::CLOCK_MONOTONIC) + total_timeout
  end

  def apply_deadline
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

  def validate_connection_uri!
    hostname = @address.delete_prefix("[").delete_suffix("]")

    if !allow_ip_addresses && FinalDestination.literal_ip?(hostname)
      raise FinalDestination::SSRFDetector::DisallowedUriError,
            "FinalDestination: literal IP addresses are disallowed"
    end

    if !allow_custom_ports && !port_allowed?(hostname)
      raise FinalDestination::SSRFDetector::DisallowedUriError,
            "FinalDestination: port #{@port} is disallowed"
    end
  end

  def port_allowed?(hostname)
    if use_ssl?
      @port == 443
    else
      @port == 80 || FinalDestination.s3_endpoint_http_port_allowed?(hostname, @port)
    end
  end

  def validate_url_policy!(req)
    policy = Thread.current[:final_destination_url_policy]
    return if !policy

    uri = request_uri_for_policy(req)
    if !uri || !policy.call(uri)
      raise FinalDestination::SSRFDetector::DisallowedUriError,
            "FinalDestination: URL blocked by policy"
    end
  end

  def request_uri_for_policy(req)
    hostname = @address.to_s.delete_prefix("[").delete_suffix("]")
    uri_host = hostname.include?(":") ? "[#{hostname}]" : hostname
    scheme = use_ssl? ? "https" : "http"
    URI.parse("#{scheme}://#{uri_host}:#{@port}#{req.path}")
  rescue URI::Error
    nil
  end
end
