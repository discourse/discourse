# frozen_string_literal: true

require "webrick"

describe FinalDestination::HTTP do
  before do
    # We need to test low-level stuff, switch off WebMock for FinalDestination::HTTP
    WebMock.enable!(except: [:final_destination])
    FinalDestination::SSRFDetector.allow_ip_lookups_in_test!
  end

  after do
    WebMock.enable!
    FinalDestination::SSRFDetector.disallow_ip_lookups_in_test!
  end

  # Runs `blk` and returns the addresses FinalDestination handed to the socket
  # layer, without letting it actually connect. The vetted, SSRF-filtered
  # addresses ride inside a Connector token; decode it and abort.
  def addresses_offered_to_socket
    offered = nil
    aborted = Class.new(StandardError)
    Socket
      .stubs(:tcp)
      .with do |host, *|
        next false unless FinalDestination::Connector.token?(host)
        offered = FinalDestination::Connector.addresses(host)
        true
      end
      .raises(aborted)
    begin
      yield
    rescue aborted
    end
    offered
  end

  def gzip_bomb
    compressed = ActiveSupport::Gzip.compress("0" * 1.megabyte)
    ->(_req, res) do
      res["Content-Encoding"] = "gzip"
      res.body = compressed
    end
  end

  def with_http_server(bind = "127.0.0.1", respond: ->(_req, res) { res.body = "hi" })
    started = Queue.new
    server =
      WEBrick::HTTPServer.new(
        BindAddress: bind,
        Port: 0,
        Logger: WEBrick::Log.new(File::NULL),
        AccessLog: [],
        StartCallback: -> { started << true },
      )
    server.mount_proc("/", &respond)
    thread = Thread.new { server.start }
    started.pop
    yield server.config[:Port]
  ensure
    server&.shutdown
    thread&.join
  end

  def elapsed
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    yield
    Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
  end

  describe "SSRF filtering" do
    it "offers only the non-private addresses to the socket layer" do
      stub_ip_lookup("example.com", %w[0.0.0.0 93.184.216.34])

      offered =
        addresses_offered_to_socket { FinalDestination::HTTP.get(URI("https://example.com")) }

      expect(offered).to eq(%w[93.184.216.34])
    end

    it "offers otherwise-blocked addresses when the host is allowlisted" do
      SiteSetting.allowed_internal_hosts = "internal.example.com"
      stub_ip_lookup("internal.example.com", %w[10.0.0.5])

      offered =
        addresses_offered_to_socket do
          FinalDestination::HTTP.get(URI("https://internal.example.com"))
        end

      expect(offered).to eq(%w[10.0.0.5])
    end

    it "caps how many addresses are offered to the socket, per family" do
      # a hostname's DNS response is attacker-controlled; a huge one must not turn
      # into an unbounded fan-out of concurrent connection attempts
      cap = FinalDestination::HTTP::MAX_ADDRESSES_PER_FAMILY
      ipv4 = Array.new(100) { |n| "93.184.216.#{n}" }
      ipv6 = Array.new(100) { |n| "2606:2800:220:1:248:1893:25c8:#{n.to_s(16)}" }
      FinalDestination::SSRFDetector.stubs(:lookup_and_filter_ips).returns(ipv6 + ipv4)

      offered =
        addresses_offered_to_socket { FinalDestination::HTTP.get(URI("https://example.com")) }

      expect(offered.count { |ip| ip.include?(":") }).to eq(cap)
      expect(offered.count { |ip| !ip.include?(":") }).to eq(cap)
    end

    it "offers private addresses when the connection allows them" do
      FinalDestination::SSRFDetector.stubs(:lookup_ips).returns(%w[169.254.169.254])

      offered =
        addresses_offered_to_socket do
          http = FinalDestination::HTTP.new("metadata.test")
          http.allow_private_addresses = true
          http.start
        end

      expect(offered).to eq(%w[169.254.169.254])
    end

    it "raises DisallowedIpError when every address is private" do
      stub_ip_lookup("example.com", %w[0.0.0.0 127.0.0.1])

      expect { FinalDestination::HTTP.get(URI("https://example.com")) }.to raise_error(
        FinalDestination::SSRFDetector::DisallowedIpError,
      )
    end

    it "raises DisallowedIpError when every address is blocked by site setting" do
      SiteSetting.blocked_ip_blocks = "98.0.0.0/8|9001:82f3::/32"
      stub_ip_lookup("ip4.example.com", %w[98.23.19.111])
      stub_ip_lookup("ip6.example.com", %w[9001:82f3:8873::3])

      expect { FinalDestination::HTTP.get(URI("https://ip4.example.com")) }.to raise_error(
        FinalDestination::SSRFDetector::DisallowedIpError,
      )
      expect { FinalDestination::HTTP.get(URI("https://ip6.example.com")) }.to raise_error(
        FinalDestination::SSRFDetector::DisallowedIpError,
      )
    end

    it "handles short IPs" do
      stub_ip_lookup("0", %w[0.0.0.0])

      expect { FinalDestination::HTTP.get(URI("https://0/path")) }.to raise_error(
        FinalDestination::SSRFDetector::DisallowedIpError,
      )
    end

    it "raises SocketError on nxdomain" do
      FinalDestination::SSRFDetector
        .stubs(:lookup_ips)
        .with { |addr| addr == "example.com" }
        .raises(SocketError)

      expect { FinalDestination::HTTP.get(URI("https://example.com")) }.to raise_error(SocketError)
    end
  end

  describe "URI validation" do
    it "rejects custom HTTP ports by default" do
      expect { FinalDestination::HTTP.get(URI("http://example.com:9100/metrics")) }.to raise_error(
        FinalDestination::SSRFDetector::DisallowedUriError,
      )
    end

    it "rejects custom HTTPS ports by default" do
      expect { FinalDestination::HTTP.get(URI("https://example.com:8443/api")) }.to raise_error(
        FinalDestination::SSRFDetector::DisallowedUriError,
      )
    end

    it "allows custom HTTP ports matching SiteSetting.s3_endpoint on allowed internal hosts" do
      SiteSetting.s3_endpoint = "http://minio.local:9000"
      SiteSetting.allowed_internal_hosts = "minio.local|discoursetest.minio.local"
      stub_ip_lookup("discoursetest.minio.local", %w[10.0.0.5])

      offered =
        addresses_offered_to_socket do
          FinalDestination::HTTP.get(URI("http://discoursetest.minio.local:9000/bucket"))
        end

      expect(offered).to eq(%w[10.0.0.5])
    end

    it "allows custom ports when allow_custom_ports is true" do
      stub_ip_lookup("example.com", %w[93.184.216.34])

      offered =
        addresses_offered_to_socket do
          FinalDestination::HTTP.start(
            "example.com",
            8443,
            use_ssl: true,
            allow_custom_ports: true,
          ) {}
        end

      expect(offered).to eq(%w[93.184.216.34])
    end

    it "rejects literal IPv4 and IPv6 addresses by default" do
      expect { FinalDestination::HTTP.get(URI("https://93.184.216.34/")) }.to raise_error(
        FinalDestination::SSRFDetector::DisallowedUriError,
      )
      expect do
        FinalDestination::HTTP.get(URI("https://[2606:2800:220:1:248:1893:25c8:1946]/"))
      end.to raise_error(FinalDestination::SSRFDetector::DisallowedUriError)
    end

    it "allows public literal IPs when allow_ip_addresses is true while still blocking private IPs" do
      stub_ip_lookup("93.184.216.34", %w[93.184.216.34])
      stub_ip_lookup("127.0.0.1", %w[127.0.0.1])

      offered =
        addresses_offered_to_socket do
          FinalDestination::HTTP.start(
            "93.184.216.34",
            443,
            use_ssl: true,
            allow_ip_addresses: true,
          ) {}
        end

      expect(offered).to eq(%w[93.184.216.34])

      expect do
        FinalDestination::HTTP.start("127.0.0.1", 80, allow_ip_addresses: true) {}
      end.to raise_error(FinalDestination::SSRFDetector::DisallowedIpError)
    end

    it "enforces Thread.current[:final_destination_url_policy] even with port and IP opt-outs" do
      stub_ip_lookup("93.184.216.34", %w[93.184.216.34])
      seen_uri = nil
      policy =
        lambda do |uri|
          seen_uri = uri
          uri.path.start_with?("/allowed")
        end

      FinalDestination.with_url_policy(policy) do
        expect do
          http = FinalDestination::HTTP.new("93.184.216.34", 8443)
          http.use_ssl = true
          http.allow_custom_ports = true
          http.allow_ip_addresses = true
          http.request(FinalDestination::HTTP::Get.new("/blocked?a=1"))
        end.to raise_error(FinalDestination::SSRFDetector::DisallowedUriError)
      end

      expect(seen_uri.to_s).to eq("https://93.184.216.34:8443/blocked?a=1")
    end
  end

  describe "connecting" do
    it "fetches over a real connection" do
      with_http_server do |port|
        FinalDestination::SSRFDetector.stubs(:lookup_and_filter_ips).returns(%w[127.0.0.1])

        body =
          FinalDestination::HTTP.start("test.invalid", port, allow_custom_ports: true) do |http|
            http.get("/").body
          end

        expect(body).to eq("hi")
      end
    end

    it "connects to a reachable address even when a blackholed one is offered first" do
      with_http_server do |port|
        # 192.0.2.1 (RFC 5737 TEST-NET-1) silently drops SYNs. Happy Eyeballs must
        # step past it to the reachable loopback address; the previous design pinned
        # the first address and would burn the whole open_timeout here.
        FinalDestination::SSRFDetector.stubs(:lookup_and_filter_ips).returns(
          %w[192.0.2.1 127.0.0.1],
        )

        body = nil
        duration =
          elapsed do
            FinalDestination::HTTP.start("test.invalid", port, allow_custom_ports: true) do |http|
              body = http.get("/").body
            end
          end

        expect(body).to eq("hi")
        expect(duration).to be < 5 # steps past the blackhole in ~250ms
      end
    end

    it "raises when the offered address refuses the connection" do
      # nothing is listening here: bind an ephemeral port then release it
      closed = TCPServer.new("127.0.0.1", 0)
      closed_port = closed.addr[1]
      closed.close
      FinalDestination::SSRFDetector.stubs(:lookup_and_filter_ips).returns(%w[127.0.0.1])

      expect do
        FinalDestination::HTTP.start(
          "test.invalid",
          closed_port,
          allow_custom_ports: true,
        ) { |http| http.get("/") }
      end.to raise_error(SystemCallError)
    end

    it "forwards net-http's open_timeout to the socket as a deadline for the whole connect" do
      # Some Ruby/net-http versions call TCPSocket.open(..., open_timeout:) with no
      # Timeout.timeout wrapper, so we must pass that deadline on to Socket.tcp;
      # dropping it would let a blackholed address hang on the OS TCP timeout.
      captured = nil
      aborted = Class.new(StandardError)
      Socket
        .stubs(:tcp)
        .with do |host, *_rest, **kwargs|
          next false unless FinalDestination::Connector.token?(host)
          captured = kwargs[:open_timeout]
          true
        end
        .raises(aborted)

      token = FinalDestination::Connector.encode("test.invalid", %w[203.0.113.1])

      expect { TCPSocket.open(token, 443, nil, nil, open_timeout: 7) }.to raise_error(aborted)
      expect(captured).to eq(7)
    end

    it "bounds the TCP connect and the TLS handshake by one open timeout" do
      server = TCPServer.new("127.0.0.1", 0)
      socket = TCPSocket.new("127.0.0.1", server.addr[1])
      Socket.stubs(:tcp).with { sleep 1 }.returns(socket)
      FinalDestination::SSRFDetector.stubs(:lookup_and_filter_ips).returns(%w[127.0.0.1])
      http = FinalDestination::HTTP.new("test.invalid", server.addr[1])
      http.use_ssl = true
      http.allow_custom_ports = true
      http.open_timeout = 1.2

      duration = elapsed { expect { http.start {} }.to raise_error(Net::OpenTimeout) }

      expect(duration).to be < 1.8
    ensure
      socket&.close
      server&.close
    end
  end

  describe "the socket patch" do
    it "leaves ordinary (non-token) TCPSocket.open calls untouched" do
      # the patch is installed globally; every non-FinalDestination socket in the
      # process must still open normally, with no injected keyword arguments
      with_http_server do |port|
        socket = TCPSocket.open("127.0.0.1", port)
        expect(socket).to be_a(TCPSocket)
        socket.close
      end
    end

    it "does not break TCPServer.open with only a port argument" do
      # TCPServer inherits TCPSocket's singleton methods, and TCPServer.open
      # takes just a port; the patch must keep that shorter form working.
      server = TCPServer.open(0)
      expect(server).to be_a(TCPServer)
    ensure
      server&.close
    end
  end

  describe "via a proxy" do
    # a fake CONNECT proxy that records the line the client tunnels with
    def with_capturing_proxy
      server = TCPServer.new("127.0.0.1", 0)
      connect_line = Queue.new
      acceptor =
        Thread.new do
          conn = server.accept
          connect_line << conn.gets
          conn.write("HTTP/1.1 200 Connection established\r\n\r\n")
          conn.close
        rescue IOError
        end
      yield server.addr[1], connect_line
    ensure
      server&.close
      acceptor&.kill
    end

    it "has the proxy connect to a vetted IP, never the token or hostname" do
      with_capturing_proxy do |proxy_port, connect_line|
        FinalDestination::SSRFDetector.stubs(:lookup_and_filter_ips).returns(%w[93.184.216.34])

        http = FinalDestination::HTTP.new("example.com", 443, "127.0.0.1", proxy_port)
        http.use_ssl = true
        http.total_timeout = 2
        begin
          http.start { |h| h.get("/") }
        rescue StandardError
          # the fake proxy never completes TLS; we only care about the CONNECT line
        end

        expect(connect_line.pop(timeout: 2)).to start_with("CONNECT 93.184.216.34:443")
      end
    end
  end

  describe "FinalDestination#get" do
    before { FinalDestination::SSRFDetector.stubs(:lookup_and_filter_ips).returns(%w[127.0.0.1]) }

    it "lets a caller stop a redirected download before the body limit" do
      respond =
        lambda do |req, res|
          if req.path == "/"
            res.status = 302
            res["Location"] = "http://test.invalid:#{req.addr[1]}/file"
          else
            res.body = "0123456789"
          end
        end

      with_http_server(respond:) do |port|
        url = "http://test.invalid:#{port}/"
        fd = FinalDestination.new(url, validate_uri: false, max_body_bytes: 4)
        body = +""
        result =
          fd.get do |_, chunk|
            next unless chunk
            body << chunk
            throw :done if body.bytesize == 4
          end

        expect(result).to eq("#{url}file")
        expect(body).to eq("0123")
      end
    end

    it "gets nothing once the body exceeds max_body_bytes" do
      received = 0

      with_http_server(respond: ->(_req, res) { res.body = "0" * 200.kilobytes }) do |port|
        fd =
          FinalDestination.new(
            "http://test.invalid:#{port}/",
            validate_uri: false,
            max_body_bytes: 100.kilobytes,
          )

        expect(fd.get { |_response, chunk, _uri| received += chunk.to_s.bytesize }).to be_nil
      end

      expect(received).to eq(100.kilobytes)
    end

    it "gets nothing when the body ends before its Content-Length" do
      server = TCPServer.new("127.0.0.1", 0)
      responder =
        Thread.new do
          client = server.accept
          client.readpartial(4096)
          client.write("HTTP/1.1 200 OK\r\nContent-Length: 12\r\n\r\nhello")
          client.close
        end
      fd = FinalDestination.new("http://test.invalid:#{server.addr[1]}/", validate_uri: false)

      expect(fd.get {}).to be_nil
    ensure
      responder&.kill
      server&.close
    end
  end

  describe "limits" do
    def limits_of(http)
      {
        read_timeout: http.read_timeout,
        total_timeout: http.total_timeout,
        max_body_bytes: http.max_body_bytes,
      }
    end

    def raise_limits(http)
      http.read_timeout = 300
      http.total_timeout = 300
      http.max_body_bytes = 1.gigabyte
      http
    end

    context "when outside a web request" do
      it "applies the background limits" do
        http = FinalDestination::HTTP.new("example.com")

        expect(limits_of(http)).to eq(
          read_timeout: 5,
          total_timeout: 10,
          max_body_bytes: 5.megabytes,
        )
        expect(http.max_retries).to eq(0)
      end

      it "lets the caller raise them" do
        http = raise_limits(FinalDestination::HTTP.new("example.com"))

        expect(limits_of(http)).to eq(
          read_timeout: 300,
          total_timeout: 300,
          max_body_bytes: 1.gigabyte,
        )
      end
    end

    it "caps connect, write and continue timeouts at the defaults" do
      http = FinalDestination::HTTP.new("example.com")
      http.open_timeout = 300
      http.write_timeout = 300
      http.continue_timeout = 300

      expect([http.open_timeout, http.write_timeout, http.continue_timeout]).to eq(
        [
          FinalDestination::HTTP::OPEN_TIMEOUT,
          FinalDestination::HTTP::WRITE_TIMEOUT,
          FinalDestination::HTTP::WRITE_TIMEOUT,
        ],
      )
    end

    it "keeps sending the body without waiting for a continue response by default" do
      http = FinalDestination::HTTP.new("example.com")
      http.continue_timeout = 2
      http.continue_timeout = nil

      expect(http.continue_timeout).to be_nil
    end

    it "never retries" do
      http = FinalDestination::HTTP.new("example.com")
      http.max_retries = 3

      expect(http.max_retries).to eq(0)
    end

    context "when inside a web request" do
      around do |example|
        Thread.current[Middleware::ProcessingRequest::PROCESSING_REQUEST_THREAD_KEY] = true
        example.run
      ensure
        Thread.current[Middleware::ProcessingRequest::PROCESSING_REQUEST_THREAD_KEY] = nil
      end

      it "applies the request limits" do
        expect(limits_of(FinalDestination::HTTP.new("example.com"))).to eq(
          read_timeout: 5,
          total_timeout: 5,
          max_body_bytes: 5.megabytes,
        )
      end

      it "does not let the caller raise them" do
        http = raise_limits(FinalDestination::HTTP.new("example.com"))

        expect(limits_of(http)).to eq(
          read_timeout: 5,
          total_timeout: 5,
          max_body_bytes: 5.megabytes,
        )
      end
    end
  end

  describe "#max_body_bytes" do
    before { FinalDestination::SSRFDetector.stubs(:lookup_and_filter_ips).returns(%w[127.0.0.1]) }

    it "caps the decompressed body by default, however the caller reads it" do
      stub_const(described_class, :MAX_BODY_BYTES, 100.kilobytes) do
        with_http_server(respond: gzip_bomb) do |port|
          http = FinalDestination::HTTP.new("test.invalid", port)
          http.allow_custom_ports = true

          expect { http.start { |h| h.request(Net::HTTP::Get.new("/")) } }.to raise_error(
            FinalDestination::ResponseTooLarge,
          )
          expect { http.start { |h| h.get("/") { |_chunk| } } }.to raise_error(
            FinalDestination::ResponseTooLarge,
          )
        end
      end
    end

    it "never hands a streaming caller bytes past the cap" do
      with_http_server(respond: ->(_req, res) { res.body = "0123456789" }) do |port|
        http = FinalDestination::HTTP.new("test.invalid", port)
        http.allow_custom_ports = true
        http.max_body_bytes = 4
        received = +""

        expect { http.start { |h| h.get("/") { |chunk| received << chunk } } }.to raise_error(
          FinalDestination::ResponseTooLarge,
        )
        expect(received).to eq("0123")
      end
    end

    it "reads a larger body when the caller raises the cap" do
      stub_const(described_class, :MAX_BODY_BYTES, 100.kilobytes) do
        with_http_server(respond: gzip_bomb) do |port|
          http = FinalDestination::HTTP.new("test.invalid", port)
          http.allow_custom_ports = true
          http.max_body_bytes = 2.megabytes

          expect(http.start { |h| h.get("/").body.bytesize }).to eq(1.megabyte)
        end
      end
    end
  end

  describe "#total_timeout" do
    def with_trickling_server
      server = TCPServer.new("127.0.0.1", 0)
      trickler =
        Thread.new do
          client = server.accept
          client.readpartial(4096)
          client.write("HTTP/1.1 200 OK\r\n")
          50.times do
            client.write("X")
            sleep 0.1
          end
        rescue IOError, SystemCallError
        ensure
          client&.close
        end
      FinalDestination::SSRFDetector.stubs(:lookup_and_filter_ips).returns(%w[127.0.0.1])

      http = FinalDestination::HTTP.new("test.invalid", server.addr[1])
      http.allow_custom_ports = true
      # The fixture serves only one connection; a retry would wait on an unanswered socket.
      http.max_retries = 0
      yield http
    ensure
      trickler&.kill
      server&.close
    end

    it "stops reading a response that trickles in past the deadline" do
      with_trickling_server do |http|
        http.total_timeout = 0.5

        duration =
          elapsed { expect { http.start { |h| h.get("/") } }.to raise_error(Net::ReadTimeout) }

        expect(duration).to be < 2
      end
    end

    it "starts the deadline at the first request after a start without a block" do
      server = TCPServer.new("127.0.0.1", 0)
      responder =
        Thread.new do
          client = server.accept
          client.readpartial(4096)
          client.write("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok")
          client.close
        end
      FinalDestination::SSRFDetector.stubs(:lookup_and_filter_ips).returns(%w[127.0.0.1])
      http = FinalDestination::HTTP.new("test.invalid", server.addr[1])
      http.allow_custom_ports = true
      http.total_timeout = 0.5
      http.start
      sleep 0.6

      expect(http.get("/").body).to eq("ok")
    ensure
      http&.finish if http&.started?
      responder&.kill
      server&.close
    end

    it "starts a fresh deadline when an earlier session made no request" do
      server = TCPServer.new("127.0.0.1", 0)
      responder =
        Thread.new do
          server.accept.close
          client = server.accept
          client.readpartial(4096)
          client.write("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok")
          client.close
        end
      FinalDestination::SSRFDetector.stubs(:lookup_and_filter_ips).returns(%w[127.0.0.1])
      http = FinalDestination::HTTP.new("test.invalid", server.addr[1])
      http.allow_custom_ports = true
      http.total_timeout = 0.5
      http.start {}
      sleep 0.6

      expect(http.start { |h| h.get("/").body }).to eq("ok")
    ensure
      responder&.kill
      server&.close
    end

    it "checks a reused connection for EOF without blocking" do
      reader, writer = IO.pipe
      io = Net::BufferedIO.new(reader).extend(described_class::DeadlineBufferedIO)
      io.deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 3

      expect(elapsed { expect(io.eof?).to eq(false) }).to be < 1

      writer.write("ok")
      writer.close

      expect(io.eof?).to eq(false)
      expect(io.read(2)).to eq("ok")
      expect(io.eof?).to eq(true)
    ensure
      reader&.close
    end

    it "stops reading past the deadline when data is always ready" do
      io = Net::BufferedIO.new(StringIO.new("x" * 100)).extend(described_class::DeadlineBufferedIO)
      io.deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) - 1

      expect { io.read(10) }.to raise_error(Net::ReadTimeout)
    end

    it "stops writing when the socket waits for a read that never comes" do
      reader, writer = IO.pipe
      socket = Object.new
      socket.define_singleton_method(:write_nonblock) { |*| :wait_readable }
      socket.define_singleton_method(:to_io) { reader }
      io = Net::BufferedIO.new(socket).extend(described_class::DeadlineBufferedIO)
      io.deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 3
      io.idle_write_timeout = 0.2

      duration = elapsed { expect { io.write("x") }.to raise_error(Net::WriteTimeout) }

      expect(duration).to be < 2
    ensure
      reader&.close
      writer&.close
    end

    it "stops writing past the deadline when the socket always accepts data" do
      io = Net::BufferedIO.new(StringIO.new).extend(described_class::DeadlineBufferedIO)
      io.deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) - 1

      expect { io.write("x") }.to raise_error(Net::WriteTimeout)
    end

    it "stops waiting on a silent server before the deadline" do
      server = TCPServer.new("127.0.0.1", 0)
      acceptor = Thread.new { server.accept.tap { |client| client.readpartial(4096) } }
      FinalDestination::SSRFDetector.stubs(:lookup_and_filter_ips).returns(%w[127.0.0.1])
      http = FinalDestination::HTTP.new("test.invalid", server.addr[1])
      http.allow_custom_ports = true
      http.read_timeout = 0.5

      duration =
        elapsed { expect { http.start { |h| h.get("/") } }.to raise_error(Net::ReadTimeout) }

      expect(duration).to be < 2
    ensure
      acceptor&.kill
      server&.close
    end

    it "stops reading a TLS response whose bytes trickle in past the deadline" do
      key = OpenSSL::PKey::RSA.new(2048)
      cert = OpenSSL::X509::Certificate.new
      cert.version = 2
      cert.serial = 1
      cert.subject = cert.issuer = OpenSSL::X509::Name.parse("/CN=test.invalid")
      cert.public_key = key.public_key
      cert.not_before = Time.now - 60
      cert.not_after = Time.now + 3600
      cert.sign(key, OpenSSL::Digest.new("SHA256"))
      context = OpenSSL::SSL::SSLContext.new
      context.cert = cert
      context.key = key

      server = TCPServer.new("127.0.0.1", 0)
      threads = []
      trickle = false
      threads << Thread.new do
        client = server.accept
        tls_side, raw_side = UNIXSocket.pair
        threads << Thread.new do
          IO.copy_stream(client, raw_side)
        rescue IOError, SystemCallError
        end
        threads << Thread.new do
          loop do
            data = raw_side.readpartial(4096)
            next client.write(data) if !trickle

            data.each_char do |byte|
              client.write(byte)
              sleep 0.05
            end
          end
        rescue IOError, SystemCallError
        end
        tls = OpenSSL::SSL::SSLSocket.new(tls_side, context)
        tls.accept
        trickle = true
        tls.gets("\r\n\r\n")
        tls.write("HTTP/1.1 200 OK\r\nContent-Length: 1000\r\n\r\n" + "x" * 1000)
        sleep 30
      rescue IOError, SystemCallError, OpenSSL::SSL::SSLError
      end
      FinalDestination::SSRFDetector.stubs(:lookup_and_filter_ips).returns(%w[127.0.0.1])

      http = FinalDestination::HTTP.new("test.invalid", server.addr[1])
      http.use_ssl = true
      http.allow_custom_ports = true
      http.allow_unverified_tls = true
      http.verify_mode = OpenSSL::SSL::VERIFY_NONE
      http.total_timeout = 1

      duration =
        elapsed { expect { http.start { |h| h.get("/") } }.to raise_error(Net::ReadTimeout) }

      expect(duration).to be < 3
    ensure
      threads&.each(&:kill)
      server&.close
    end

    it "stops writing a request body the server reads slowly" do
      server = TCPServer.new("127.0.0.1", 0)
      drainer =
        Thread.new do
          client = server.accept
          loop do
            client.readpartial(64.kilobytes)
            sleep 0.01
          end
        rescue IOError, SystemCallError
        end
      FinalDestination::SSRFDetector.stubs(:lookup_and_filter_ips).returns(%w[127.0.0.1])
      http = FinalDestination::HTTP.new("test.invalid", server.addr[1])
      http.allow_custom_ports = true
      http.total_timeout = 0.5
      request = Net::HTTP::Post.new("/")
      request.body = "X" * 20.megabytes

      duration =
        elapsed do
          expect { http.start { |h| h.request(request) } }.to raise_error(Net::WriteTimeout)
        end

      expect(duration).to be < 2
    ensure
      drainer&.kill
      server&.close
    end

    it "stops writing a request body the server does not read" do
      server = TCPServer.new("127.0.0.1", 0)
      acceptor = Thread.new { server.accept }
      FinalDestination::SSRFDetector.stubs(:lookup_and_filter_ips).returns(%w[127.0.0.1])
      http = FinalDestination::HTTP.new("test.invalid", server.addr[1])
      http.allow_custom_ports = true
      http.write_timeout = 0.5
      request = Net::HTTP::Post.new("/")
      request.body = "X" * 50.megabytes

      duration =
        elapsed do
          expect { http.start { |h| h.request(request) } }.to raise_error(Net::WriteTimeout)
        end

      expect(duration).to be < 2
    ensure
      acceptor&.kill
      server&.close
    end

    it "stops waiting for a continue response at the deadline" do
      server = TCPServer.new("127.0.0.1", 0)
      acceptor = Thread.new { server.accept }
      FinalDestination::SSRFDetector.stubs(:lookup_and_filter_ips).returns(%w[127.0.0.1])
      http = FinalDestination::HTTP.new("test.invalid", server.addr[1])
      http.allow_custom_ports = true
      http.total_timeout = 0.5
      http.continue_timeout = 5
      request = Net::HTTP::Post.new("/", "Expect" => "100-continue")
      request.body = "payload"

      duration =
        elapsed { expect { http.start { |h| h.request(request) } }.to raise_error(Timeout::Error) }

      expect(duration).to be < 2
    ensure
      acceptor&.kill
      server&.close
    end

    it "counts DNS and connect time against the deadline" do
      dns_timeout = nil
      connect_timeout = nil
      aborted = Class.new(StandardError)
      FinalDestination::SSRFDetector
        .expects(:lookup_and_filter_ips)
        .with { |_name, timeout:, **| dns_timeout = timeout }
        .returns(%w[203.0.113.1])
      Socket
        .stubs(:tcp)
        .with { |*_args, **kwargs| connect_timeout = kwargs[:open_timeout] }
        .raises(aborted)

      expect { FinalDestination.resolve("http://test.invalid", total_timeout: 0.5) }.to raise_error(
        aborted,
      )
      expect(dns_timeout).to be <= 0.5
      expect(connect_timeout).to be <= 0.5
    end

    it "applies a deadline when the caller sets none" do
      stub_const(described_class, :BACKGROUND_TIMEOUT, 0.5) do
        with_trickling_server do |http|
          duration =
            elapsed { expect { http.start { |h| h.get("/") } }.to raise_error(Net::ReadTimeout) }

          expect(duration).to be < 2
        end
      end
    end
  end

  describe "argument validation" do
    it "rejects a nil address" do
      expect { FinalDestination::HTTP.start(nil) {} }.to raise_error(ArgumentError)
    end

    it "rejects an empty address" do
      expect { FinalDestination::HTTP.start("") {} }.to raise_error(ArgumentError)
    end
  end

  describe "certificate verification" do
    subject(:http) { FinalDestination::HTTP.new("example.com", 443) }

    it "refuses to connect with certificate verification disabled" do
      http.verify_mode = OpenSSL::SSL::VERIFY_NONE

      expect { http.start {} }.to raise_error(ArgumentError, /certificate verification/)
    end

    it "refuses to connect with hostname verification disabled" do
      http.verify_hostname = false

      expect { http.start {} }.to raise_error(ArgumentError, /hostname verification/)
    end

    it "refuses to connect with a certificate verification callback" do
      http.verify_callback = ->(*) { true }

      expect { http.start {} }.to raise_error(ArgumentError, /certificate verification/)
    end

    it "accepts verifying modes" do
      http.verify_mode = OpenSSL::SSL::VERIFY_PEER
      http.verify_hostname = true

      expect(http.verify_mode).to eq(OpenSSL::SSL::VERIFY_PEER)
      expect(http.verify_hostname).to eq(true)
    end

    it "can be disabled with an explicit opt-in set before or after the mode" do
      FinalDestination::SSRFDetector.stubs(:lookup_and_filter_ips).returns(%w[127.0.0.1])
      http = FinalDestination::HTTP.new("example.com", 1)
      http.allow_custom_ports = true
      http.verify_mode = OpenSSL::SSL::VERIFY_NONE
      http.verify_hostname = false
      http.allow_unverified_tls = true

      expect { http.start {} }.to raise_error(SystemCallError)
    end
  end
end
