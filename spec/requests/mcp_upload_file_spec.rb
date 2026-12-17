# frozen_string_literal: true

describe "MCP remote file uploads" do
  fab!(:member) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:other_member) { Fabricate(:user, refresh_auto_groups: true) }

  let(:client) do
    McpOauthClient.create!(
      client_id: "upload-spec-client",
      name: "Upload spec client",
      registration_type: "pre_registered",
      trust_state: "approved",
      redirect_uris: ["http://127.0.0.1/callback"],
    )
  end

  before do
    SiteSetting.mcp_server_enabled = true
    McpPrimitive.create!(kind: "tool", identifier: "discourse_upload_file", enabled: true)
    McpGroupScope.create!(
      group_id: Group::AUTO_GROUPS[:logged_in_users],
      scope: DiscourseMcp::Scopes::CONTENT_WRITE,
    )
  end

  def token_for(user)
    grant =
      DiscourseMcp::OAuth::AuthorizationGrant.create!(
        user:,
        client:,
        redirect_uri: client.redirect_uris.first,
        requested_scopes: [DiscourseMcp::INITIAL_SCOPE, DiscourseMcp::Scopes::CONTENT_WRITE],
      )
    McpOauthAccessToken.issue!(authorization: grant)
  end

  def mcp_headers(token)
    {
      "HTTP_AUTHORIZATION" => "Bearer #{token}",
      "CONTENT_TYPE" => "application/json",
      "HTTP_ACCEPT" => "application/json, text/event-stream",
      "HTTP_MCP_PROTOCOL_VERSION" => DiscourseMcp::PROTOCOL_VERSION,
      "HTTP_MCP_METHOD" => "tools/call",
      "HTTP_MCP_NAME" => "discourse_upload_file",
    }
  end

  def upload_payload(arguments, id: 1)
    {
      jsonrpc: "2.0",
      id:,
      method: "tools/call",
      params: {
        name: "discourse_upload_file",
        arguments:,
        _meta: {
          "io.modelcontextprotocol/protocolVersion" => DiscourseMcp::PROTOCOL_VERSION,
          "io.modelcontextprotocol/clientCapabilities" => {
          },
        },
      },
    }
  end

  def parse_hijacked_json(io)
    JSON.parse(io.string.split("\r\n\r\n", 2).last)
  end

  def with_local_http_server(responder)
    WebMock.enable!(except: [:final_destination])
    FinalDestination::SSRFDetector.stubs(:lookup_and_filter_ips).returns(["127.0.0.1"])
    server = TCPServer.new("127.0.0.1", 0)
    port = server.addr[1]
    SiteSetting.s3_endpoint = "http://remote.example:#{port}"
    SiteSetting.allowed_internal_hosts = "remote.example"
    threads = []
    accept_thread =
      Thread.new do
        loop do
          socket = server.accept
          threads << Thread.new(socket) do |client_socket|
            request_line = client_socket.gets
            next if request_line.nil?

            path = request_line.split(" ")[1]
            loop do
              line = client_socket.gets
              break if line.nil? || line == "\r\n"
            end

            responder.call(client_socket, path, port)
          rescue IOError, Errno::EPIPE, Errno::ECONNRESET
            nil
          ensure
            client_socket&.close
          end
        end
      rescue IOError
        nil
      end

    yield port
  ensure
    server&.close
    accept_thread&.kill&.join
    threads&.each { |thread| thread.kill.join }
    WebMock.enable!
  end

  describe "POST /mcp discourse_upload_file" do
    it "defers remote uploads off the web worker and bounds wall time across redirects" do
      png_bytes = File.binread(Rails.root.join("spec/fixtures/images/logo.png"))
      token = token_for(member)
      responder =
        lambda do |socket, path, port|
          case path
          when "/logo.png"
            socket.write(
              "HTTP/1.1 200 OK\r\nContent-Type: image/png\r\nContent-Length: #{png_bytes.bytesize}\r\n\r\n",
            )
            socket.write(png_bytes)
          when "/redirect"
            sleep 0.55
            socket.write(
              "HTTP/1.1 302 Found\r\nLocation: http://remote.example:#{port}/slow.png\r\nContent-Length: 0\r\n\r\n",
            )
          when "/slow.png"
            socket.write(
              "HTTP/1.1 200 OK\r\nContent-Type: image/png\r\nContent-Length: 10000\r\n\r\n",
            )
            60.times do
              sleep 0.05
              socket.write("x")
            end
          end
        end

      with_local_http_server(responder) do |port|
        stub_const(DiscourseMcp::Tools::UploadFile, :DOWNLOAD_TIMEOUT_SECONDS, 0.8) do
          fast_io = StringIO.new
          Scheduler::Defer.capture_later do
            post "/mcp",
                 params:
                   upload_payload(
                     { upload_type: "composer", url: "http://remote.example:#{port}/logo.png" },
                     id: 1,
                   ).to_json,
                 headers: mcp_headers(token),
                 env: {
                   "rack.hijack" => -> { fast_io },
                 }

            expect(response.status).to eq(418)
            expect(fast_io.string).to be_empty
            expect(Upload.where(user_id: member.id).count).to eq(0)
            expect(McpAuditLog.count).to eq(0)
          end

          expect(fast_io.string).to start_with("HTTP/1.1 200")
          fast_body = parse_hijacked_json(fast_io)
          expect(fast_body.dig("result", "isError")).to eq(false)
          expect(Upload.where(user_id: member.id).count).to eq(1)
          expect(McpAuditLog.last).to have_attributes(
            tool: "discourse_upload_file",
            outcome: "success",
            user_id: member.id,
          )

          slow_io = StringIO.new
          worker_elapsed = nil
          total_start = Process.clock_gettime(Process::CLOCK_MONOTONIC)

          Scheduler::Defer.capture_later do
            worker_start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
            post "/mcp",
                 params:
                   upload_payload(
                     { upload_type: "composer", url: "http://remote.example:#{port}/redirect" },
                     id: 2,
                   ).to_json,
                 headers: mcp_headers(token),
                 env: {
                   "rack.hijack" => -> { slow_io },
                 }
            worker_elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - worker_start
            expect(response.status).to eq(418)
          end

          total_elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - total_start

          expect(worker_elapsed).to be < 0.35
          expect(total_elapsed).to be < 1.15
          expect(slow_io.string).to start_with("HTTP/1.1 200")
          slow_body = parse_hijacked_json(slow_io)
          expect(slow_body.dig("result", "isError")).to eq(true)
          expect(Upload.where(user_id: member.id).count).to eq(1)
        end
      end
    end

    it "discards incomplete permitted text and pdf downloads without storing uploads" do
      SiteSetting.authorized_extensions = "jpg|jpeg|png|gif|txt|pdf"
      pdf_bytes = File.binread(Rails.root.join("spec/fixtures/pdf/small.pdf"))
      token = token_for(member)
      responder =
        lambda do |socket, path, _port|
          case path
          when "/slow.txt"
            socket.write(
              "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: 5000\r\n\r\nhello world\n",
            )
            40.times do
              sleep 0.05
              socket.write("a")
            end
          when "/slow.pdf"
            socket.write(
              "HTTP/1.1 200 OK\r\nContent-Type: application/pdf\r\nContent-Length: #{pdf_bytes.bytesize * 2}\r\n\r\n",
            )
            socket.write(pdf_bytes)
            40.times do
              sleep 0.05
              socket.write("0")
            end
          when "/ok.txt"
            body = "hello world\n"
            socket.write(
              "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: #{body.bytesize}\r\n\r\n#{body}",
            )
          end
        end

      with_local_http_server(responder) do |port|
        stub_const(DiscourseMcp::Tools::UploadFile, :DOWNLOAD_TIMEOUT_SECONDS, 0.4) do
          %w[/slow.txt /slow.pdf].each_with_index do |path, index|
            io = StringIO.new
            Scheduler::Defer.capture_later do
              post "/mcp",
                   params:
                     upload_payload(
                       { upload_type: "composer", url: "http://remote.example:#{port}#{path}" },
                       id: index + 1,
                     ).to_json,
                   headers: mcp_headers(token),
                   env: {
                     "rack.hijack" => -> { io },
                   }
              expect(response.status).to eq(418)
            end

            expect(io.string).to start_with("HTTP/1.1 200")
            body = parse_hijacked_json(io)
            expect(body.dig("result", "isError")).to eq(true)
            expect(Upload.where(user_id: member.id).count).to eq(0)
          end

          complete_io = StringIO.new
          Scheduler::Defer.capture_later do
            post "/mcp",
                 params:
                   upload_payload(
                     { upload_type: "composer", url: "http://remote.example:#{port}/ok.txt" },
                     id: 3,
                   ).to_json,
                 headers: mcp_headers(token),
                 env: {
                   "rack.hijack" => -> { complete_io },
                 }
            expect(response.status).to eq(418)
          end

          expect(complete_io.string).to start_with("HTTP/1.1 200")
          complete_body = parse_hijacked_json(complete_io)
          expect(complete_body.dig("result", "isError")).to eq(false)
          expect(Upload.where(user_id: member.id).count).to eq(1)
        end
      end
    end

    it "limits each user to one in-flight deferred call and schedules in the user's queue bucket" do
      png_base64 =
        Base64.strict_encode64(File.binread(Rails.root.join("spec/fixtures/images/logo.png")))
      member_token = token_for(member)
      other_token = token_for(other_member)
      arguments = { upload_type: "composer", image_data: png_base64, filename: "logo.png" }

      first_io = StringIO.new
      other_io = StringIO.new

      Scheduler::Defer.capture_later do
        post "/mcp",
             params: upload_payload(arguments, id: 1).to_json,
             headers: mcp_headers(member_token),
             env: {
               "rack.hijack" => -> { first_io },
             }
        expect(response.status).to eq(418)

        post "/mcp",
             params: upload_payload(arguments, id: 2).to_json,
             headers: mcp_headers(member_token),
             env: {
               "rack.hijack" => -> { StringIO.new },
             }
        expect(response.status).to eq(429)
        expect(response.headers["Retry-After"].to_i).to be >= 1
        expect(response.parsed_body.dig("error", "code")).to eq(-32_000)
        expect(response.parsed_body.dig("error", "message")).to eq("Rate limit exceeded")
        expect(McpAuditLog.last).to have_attributes(
          user_id: member.id,
          outcome: "rate_limited",
          http_status: 429,
        )

        post "/mcp",
             params: upload_payload(arguments, id: 3).to_json,
             headers: mcp_headers(other_token),
             env: {
               "rack.hijack" => -> { other_io },
             }
        expect(response.status).to eq(418)
      end

      expect(first_io.string).to start_with("HTTP/1.1 200")
      expect(other_io.string).to start_with("HTTP/1.1 200")

      Scheduler::Defer.stubs(:later).raises(WorkQueue::WorkQueueFull.new)
      post "/mcp",
           params: upload_payload(arguments, id: 4).to_json,
           headers: mcp_headers(member_token),
           env: {
             "rack.hijack" => -> { StringIO.new },
           }
      expect(response.status).to eq(503)
      Scheduler::Defer.unstub(:later)

      after_503_io = StringIO.new
      Scheduler::Defer.capture_later do
        post "/mcp",
             params: upload_payload(arguments, id: 5).to_json,
             headers: mcp_headers(member_token),
             env: {
               "rack.hijack" => -> { after_503_io },
             }
        expect(response.status).to eq(418)
      end
      expect(after_503_io.string).to start_with("HTTP/1.1 200")

      Scheduler::Defer.pause
      Scheduler::Defer.async = true
      50.times { Scheduler::Defer.later("fill nil bucket", force: false, current_user: nil) {} }

      user_bucket_io = StringIO.new
      post "/mcp",
           params: upload_payload(arguments, id: 6).to_json,
           headers: mcp_headers(member_token),
           env: {
             "rack.hijack" => -> { user_bucket_io },
           }
      expect(response.status).to eq(418)
      Scheduler::Defer.do_all_work
      expect(user_bucket_io.string).to start_with("HTTP/1.1 200")
    ensure
      Scheduler::Defer.stop!
      Scheduler::Defer.async = false
      Scheduler::Defer.resume
      Scheduler::Defer.do_all_work
    end
  end
end
