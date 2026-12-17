# frozen_string_literal: true

describe "MCP transport" do
  fab!(:admin)

  let(:client) do
    McpOauthClient.create!(
      client_id: "request-spec-client",
      name: "Request spec client",
      registration_type: "pre_registered",
      trust_state: "approved",
      redirect_uris: ["http://127.0.0.1/callback"],
    )
  end
  let(:authorization) do
    DiscourseMcp::OAuth::AuthorizationGrant.create!(
      user: admin,
      client: client,
      redirect_uri: client.redirect_uris.first,
      requested_scopes: %w[mcp:profile:read],
    )
  end
  let(:access_token) { McpOauthAccessToken.issue!(authorization: authorization) }
  let(:headers) do
    {
      "HTTP_AUTHORIZATION" => "Bearer #{access_token}",
      "CONTENT_TYPE" => "application/json",
      "HTTP_ACCEPT" => "application/json, text/event-stream",
      "HTTP_MCP_PROTOCOL_VERSION" => DiscourseMcp::PROTOCOL_VERSION,
      "HTTP_MCP_METHOD" => "tools/call",
      "HTTP_MCP_NAME" => "discourse_current_user_get",
    }
  end
  let(:classic_headers) do
    headers.slice("HTTP_AUTHORIZATION", "CONTENT_TYPE", "HTTP_ACCEPT").merge(
      "HTTP_MCP_PROTOCOL_VERSION" => "2025-11-25",
    )
  end
  let(:initialize_payload) do
    {
      jsonrpc: "2.0",
      id: 0,
      method: "initialize",
      params: {
        protocolVersion: "2025-11-25",
        capabilities: {
          roots: {
            listChanged: true,
          },
        },
        clientInfo: {
          name: "compatible-client",
          version: "1.0.0",
        },
      },
    }
  end
  let(:payload) do
    {
      jsonrpc: "2.0",
      id: 1,
      method: "tools/call",
      params: {
        name: "discourse_current_user_get",
        arguments: {
        },
        _meta: {
          "io.modelcontextprotocol/protocolVersion" => DiscourseMcp::PROTOCOL_VERSION,
          "io.modelcontextprotocol/clientCapabilities" => {
          },
        },
      },
    }
  end

  before do
    SiteSetting.mcp_server_enabled = true
    McpPrimitive.create!(kind: "tool", identifier: "discourse_current_user_get", enabled: true)
  end

  def defer_current_user_tool
    registry = DiscourseMcp::Registry.new
    registry.register_tool(
      "discourse_current_user_get",
      title: "Deferred current user",
      description: "An opt-in deferred tool",
      required_scopes: [DiscourseMcp::Scopes::PROFILE_READ],
      implementation: DiscourseMcp::Tools::CurrentUser,
      defer: true,
    )
    allow(DiscourseMcp).to receive(:registry).and_return(registry)
  end

  describe "#create" do
    fab!(:category)

    it "lets a tool choose a smaller result when the complete response exceeds the byte limit" do
      name = "size_aware_tool"
      full_result = DiscourseMcp::ToolHelpers.text_and_structured(message: "雪" * 3000)
      fallback = DiscourseMcp::ToolHelpers.text_and_structured(message: "short")
      registry = DiscourseMcp::Registry.new
      registry.register_tool(
        name,
        title: "Size-aware tool",
        description: "Returns a message that fits the response",
        required_scopes: [DiscourseMcp::Scopes::PROFILE_READ],
        implementation: ->(arguments:, request_context:) do
          request_context.result_fits?(full_result) ? full_result : fallback
        end,
      )
      allow(DiscourseMcp).to receive(:registry).and_return(registry)
      McpPrimitive.create!(kind: "tool", identifier: name, enabled: true)
      request_headers = headers.merge("HTTP_MCP_NAME" => name)
      request_payload = payload.deep_merge(id: 'request-"雪"', params: { name: })

      post "/mcp", params: request_payload.to_json, headers: request_headers
      expect(response.parsed_body.dig("result", "structuredContent")).to eq(
        full_result[:structuredContent].stringify_keys,
      )
      SiteSetting.mcp_max_response_bytes = response.body.bytesize

      post "/mcp", params: request_payload.to_json, headers: request_headers
      expect(response.body.bytesize).to eq(SiteSetting.mcp_max_response_bytes)
      expect(response.parsed_body.dig("result", "structuredContent")).to eq(
        full_result[:structuredContent].stringify_keys,
      )

      request_payload[:id] += "x"
      post "/mcp", params: request_payload.to_json, headers: request_headers
      expect(response.status).to eq(200)
      expect(response.parsed_body.dig("result", "structuredContent")).to eq(
        fallback[:structuredContent].stringify_keys,
      )
    end

    it "requires repository scope rather than theme scope for source access" do
      name = "discourse_source_version"
      McpPrimitive.create!(kind: "tool", identifier: name, enabled: true)
      authorization.scope_records.create!(name: DiscourseMcp::Scopes::THEMES_READ)
      request_payload = payload.deep_dup
      request_payload[:params][:name] = name
      request_headers = headers.merge("HTTP_MCP_NAME" => name)

      post "/mcp", params: request_payload.to_json, headers: request_headers
      expect(response.status).to eq(403)

      authorization.scope_records.create!(name: DiscourseMcp::Scopes::REPOSITORY_READ)
      request_headers[
        "HTTP_AUTHORIZATION"
      ] = "Bearer #{McpOauthAccessToken.issue!(authorization: authorization)}"
      post "/mcp", params: request_payload.to_json, headers: request_headers
      expect(response.status).to eq(200)
      expect(response.parsed_body.dig("result", "isError")).to eq(false)
      expect(response.parsed_body.dig("result", "structuredContent", "source")).to include(
        "site_version" => Discourse::VERSION::STRING,
        "source_revision" => Discourse.git_version,
        "public_permalink_verified" => false,
      )
    end

    it "requires theme write scope and returns compilation failures without changing saved code" do
      theme = Fabricate(:theme, component: true)
      name = "discourse_set_theme_code"
      McpPrimitive.create!(kind: "tool", identifier: name, enabled: true)
      request_payload = payload.deep_dup
      request_payload[:params][:name] = name
      request_payload[:params][:arguments] = {
        theme_id: theme.id,
        expected_code_revision: DiscourseMcp::Tools::ThemeSupport.code_revision(theme),
        css: "body { color: red; }",
      }
      request_headers = headers.merge("HTTP_MCP_NAME" => name)

      post "/mcp", params: request_payload.to_json, headers: request_headers
      expect(response.status).to eq(403)
      expect(theme.reload.theme_fields).to be_empty

      authorization.scope_records.create!(name: DiscourseMcp::Scopes::THEMES_WRITE)
      request_headers[
        "HTTP_AUTHORIZATION"
      ] = "Bearer #{McpOauthAccessToken.issue!(authorization: authorization)}"
      post "/mcp", params: request_payload.to_json, headers: request_headers
      expect(response.status).to eq(200)
      expect(response.parsed_body.dig("result", "isError")).to eq(false)
      saved = response.parsed_body.dig("result", "structuredContent")
      expect(saved["verification"]).to include("saved" => true, "browser_verified" => false)

      request_payload[:params][:arguments].merge!(
        expected_code_revision: saved.dig("theme", "code_revision"),
        css: "body { color: blue;",
      )
      post "/mcp", params: request_payload.to_json, headers: request_headers
      expect(response.status).to eq(200)
      expect(response.parsed_body.dig("result", "isError")).to eq(true)
      expect(theme.reload.theme_fields.find_by(name: "scss").value).to eq("body { color: red; }")
    end

    it "requires moderation scope rather than content scope to pin topics" do
      topic = Fabricate(:topic)
      name = "discourse_set_topic_pin"
      McpPrimitive.create!(kind: "tool", identifier: name, enabled: true)
      authorization.scope_records.create!(name: DiscourseMcp::Scopes::CONTENT_WRITE)
      request_payload = payload.deep_dup
      request_payload[:params][:name] = name
      request_payload[:params][:arguments] = { topic_id: topic.id, mode: "global" }
      request_headers = headers.merge("HTTP_MCP_NAME" => name)

      post "/mcp", params: request_payload.to_json, headers: request_headers
      expect(response.status).to eq(403)
      expect(topic.reload.pinned_at).to be_nil

      authorization.scope_records.create!(name: DiscourseMcp::Scopes::MODERATION_WRITE)
      request_headers[
        "HTTP_AUTHORIZATION"
      ] = "Bearer #{McpOauthAccessToken.issue!(authorization: authorization)}"
      post "/mcp", params: request_payload.to_json, headers: request_headers
      expect(response.status).to eq(200)
      expect(response.parsed_body.dig("result", "isError")).to eq(false)
      expect(topic.reload.pinned_globally).to eq(true)
      expect(DiscourseMcp.registry.find(:tool, name).risk).to eq(:moderation)
    end

    it "requires moderation scope for user restrictions and returns persisted state" do
      user = Fabricate(:user)
      request_payload = payload.deep_dup
      unscoped_headers = headers
      authorization.scope_records.create!(name: DiscourseMcp::Scopes::MODERATION_WRITE)
      scoped_headers =
        headers.merge(
          "HTTP_AUTHORIZATION" =>
            "Bearer #{McpOauthAccessToken.issue!(authorization: authorization)}",
        )

      %w[suspend unsuspend silence unsilence].each do |operation|
        name = "discourse_#{operation}_user"
        McpPrimitive.create!(kind: "tool", identifier: name, enabled: true)
        request_payload[:params][:name] = name
        arguments = { username: user.username, confirm: true }
        if %w[suspend silence].include?(operation)
          arguments.merge!(duration_days: 2, reason: "Repeated abuse")
        end
        request_payload[:params][:arguments] = arguments
        post "/mcp",
             params: request_payload.to_json,
             headers: unscoped_headers.merge("HTTP_MCP_NAME" => name)
        expect(response.status).to eq(403)

        post "/mcp",
             params: request_payload.to_json,
             headers: scoped_headers.merge("HTTP_MCP_NAME" => name)
        expect(response.status).to eq(200)
        expect(response.parsed_body.dig("result", "isError")).to eq(false)
        expect(response.parsed_body.dig("result", "structuredContent")).to include(
          "operation" => operation,
          "changed" => true,
          "user" =>
            include(
              "id" => user.id,
              "suspended" => user.reload.suspended?,
              "silenced" => user.silenced?,
            ),
        )
      end
    end

    it "requires moderation scope to close and reopen topics" do
      topic = Fabricate(:topic)
      McpPrimitive.create!(kind: "tool", identifier: "discourse_set_topic_closed", enabled: true)
      request_payload = payload.deep_dup
      request_payload[:params][:name] = "discourse_set_topic_closed"
      request_payload[:params][:arguments] = { topic_id: topic.id, closed: true }
      post "/mcp",
           params: request_payload.to_json,
           headers: headers.merge("HTTP_MCP_NAME" => "discourse_set_topic_closed")
      expect(response.status).to eq(403)
      expect(topic.reload.closed).to eq(false)
      authorization.scope_records.create!(name: DiscourseMcp::Scopes::MODERATION_WRITE)
      request_headers =
        headers.merge(
          "HTTP_MCP_NAME" => "discourse_set_topic_closed",
          "HTTP_AUTHORIZATION" =>
            "Bearer #{McpOauthAccessToken.issue!(authorization: authorization)}",
        )

      [true, false].each do |closed|
        request_payload[:params][:arguments] = { topic_id: topic.id, closed: closed }
        post "/mcp", params: request_payload.to_json, headers: request_headers
        expect(response.status).to eq(200)
        expect(response.parsed_body.dig("result", "isError")).to eq(false)
        expect(response.parsed_body.dig("result", "structuredContent")).to include(
          "topic_id" => topic.id,
          "closed" => closed,
        )
        expect(topic.reload.closed).to eq(closed)
      end
    end

    it "returns topic validation errors and accepts a corrected category" do
      SiteSetting.allow_uncategorized_topics = false
      McpPrimitive.create!(kind: "tool", identifier: "discourse_create_topic", enabled: true)
      authorization.scope_records.create!(name: DiscourseMcp::Scopes::CONTENT_WRITE)
      arguments = {
        title: "A topic created through MCP",
        raw: "A complete topic body for this test.",
      }
      request_payload = payload.deep_dup
      request_payload[:params][:name] = "discourse_create_topic"
      request_payload[:params][:arguments] = arguments
      request_headers = headers.merge("HTTP_MCP_NAME" => "discourse_create_topic")

      post "/mcp", params: request_payload.to_json, headers: request_headers

      expect(response.status).to eq(200)
      expect(response.parsed_body.dig("result", "isError")).to eq(true)
      expect(response.parsed_body.dig("result", "content").sole["text"]).to include(
        "Category can't be blank",
      )

      arguments[:category_id] = category.id
      post "/mcp", params: request_payload.to_json, headers: request_headers

      expect(response.status).to eq(200)
      expect(response.parsed_body.dig("result", "isError")).to eq(false)
      topic = Topic.find(response.parsed_body.dig("result", "structuredContent", "topic_id"))
      expect(topic).to have_attributes(category_id: category.id, user_id: admin.id)
    end
  end

  it "runs fast tools without waiting for deferred work" do
    io = StringIO.new
    Scheduler::Defer.capture_later do
      post "/mcp", params: payload.to_json, headers:, env: { "rack.hijack" => -> { io } }
      expect(response.status).to eq(200)
      expect(response.parsed_body.dig("result", "structuredContent", "username")).to eq(
        admin.username,
      )
      expect(io.string).to be_empty
      expect(McpAuditLog.last.outcome).to eq("success")
    end
  end

  it "runs opt-in tools after releasing the request worker and records their results" do
    defer_current_user_tool
    io = StringIO.new
    Scheduler::Defer.capture_later do
      post "/mcp", params: payload.to_json, headers:, env: { "rack.hijack" => -> { io } }
      expect(response.status).to eq(418)
      expect(io.string).to be_empty
      expect(McpAuditLog.count).to eq(0)
    end
    expect(io.string).to start_with("HTTP/1.1 200")
    result = JSON.parse(io.string.split("\r\n\r\n", 2).last)
    expect(result.dig("result", "isError")).to eq(false)
    expect(McpAuditLog.last).to have_attributes(
      tool: "discourse_current_user_get",
      outcome: "success",
    )
  end

  it "defers discourse_upload_file under the authenticated user's queue bucket and discards incomplete downloads" do
    SiteSetting.authorized_extensions = "jpg|jpeg|png|gif|txt"
    McpPrimitive.create!(kind: "tool", identifier: "discourse_upload_file", enabled: true)
    authorization.scope_records.create!(name: DiscourseMcp::Scopes::CONTENT_WRITE)
    upload_token = McpOauthAccessToken.issue!(authorization:)
    upload_headers =
      headers.merge(
        "HTTP_AUTHORIZATION" => "Bearer #{upload_token}",
        "HTTP_MCP_NAME" => "discourse_upload_file",
      )

    stub_request(:get, "https://example.com/logo.png").to_return(
      status: 200,
      body: File.binread(Rails.root.join("spec/fixtures/images/logo.png")),
      headers: {
        "Content-Type" => "image/png",
      },
    )

    received_timeouts = []
    allow(FinalDestination).to receive(:new).and_wrap_original do |method, *args, **kwargs|
      received_timeouts << kwargs[:total_timeout]
      method.call(*args, **kwargs)
    end

    Scheduler::Defer.pause
    Scheduler::Defer.async = true
    50.times { Scheduler::Defer.later("fill nil bucket", force: false, current_user: nil) {} }

    io = StringIO.new
    request_payload =
      payload.deep_merge(
        params: {
          name: "discourse_upload_file",
          arguments: {
            upload_type: "composer",
            url: "https://example.com/logo.png",
          },
        },
      )
    post "/mcp",
         params: request_payload.to_json,
         headers: upload_headers,
         env: {
           "rack.hijack" => -> { io },
         }

    expect(response.status).to eq(418)
    expect(Upload.where(user_id: admin.id).count).to eq(0)

    Scheduler::Defer.do_all_work
    expect(io.string).to start_with("HTTP/1.1 200")
    expect(JSON.parse(io.string.split("\r\n\r\n", 2).last).dig("result", "isError")).to eq(false)
    expect(received_timeouts).to eq([nil])
    expect(Upload.where(user_id: admin.id).count).to eq(1)

    incomplete_response = Net::HTTPOK.new("1.1", "200", "OK")
    incomplete_response["content-type"] = "text/plain"
    FinalDestination
      .any_instance
      .stubs(:get)
      .yields(incomplete_response, "partial", URI("https://example.com/incomplete.txt"))
      .returns(nil)

    incomplete_io = StringIO.new
    incomplete_payload =
      payload.deep_merge(
        params: {
          name: "discourse_upload_file",
          arguments: {
            upload_type: "composer",
            url: "https://example.com/incomplete.txt",
          },
        },
      )
    post "/mcp",
         params: incomplete_payload.to_json,
         headers: upload_headers,
         env: {
           "rack.hijack" => -> { incomplete_io },
         }

    expect(response.status).to eq(418)
    Scheduler::Defer.do_all_work
    expect(incomplete_io.string).to start_with("HTTP/1.1 200")
    expect(
      JSON.parse(incomplete_io.string.split("\r\n\r\n", 2).last).dig("result", "isError"),
    ).to eq(true)
    expect(Upload.where(user_id: admin.id).count).to eq(1)

    50.times { Scheduler::Defer.later("fill user bucket", force: false, current_user: admin.id) {} }
    post "/mcp",
         params: request_payload.to_json,
         headers: upload_headers,
         env: {
           "rack.hijack" => -> { StringIO.new },
         }
    expect(response.status).to eq(503)
  ensure
    Scheduler::Defer.stop!
    Scheduler::Defer.async = false
    Scheduler::Defer.resume
    Scheduler::Defer.do_all_work
  end

  it "rejects a token revoked while a tool call waits to run" do
    defer_current_user_tool
    io = StringIO.new
    Scheduler::Defer.capture_later do
      post "/mcp", params: payload.to_json, headers:, env: { "rack.hijack" => -> { io } }
      McpOauthAccessToken.where(mcp_oauth_authorization_id: authorization.id).update_all(
        revoked_at: Time.current,
      )
    end
    expect(io.string).to start_with("HTTP/1.1 401")
    expect(io.string.downcase).to include("www-authenticate:")
    expect(McpAuditLog.count).to eq(0)
  end

  it "preserves rate-limit responses raised by deferred tools" do
    RateLimiter.enable
    registry = DiscourseMcp::Registry.new
    registry.register_tool(
      "limited_tool",
      title: "Limited tool",
      description: "A tool with its own rate limit",
      defer: true,
      required_scopes: [DiscourseMcp::Scopes::PROFILE_READ],
      implementation: ->(arguments:, request_context:) do
        RateLimiter.new(
          request_context.user,
          "mcp-deferred-tool",
          1,
          1.minute,
          apply_limit_to_staff: true,
        ).performed!
        DiscourseMcp::ToolHelpers.text_and_structured(allowed: true)
      end,
    )
    allow(DiscourseMcp).to receive(:registry).and_return(registry)
    McpPrimitive.create!(kind: "tool", identifier: "limited_tool", enabled: true)
    request_payload = payload.deep_merge(params: { name: "limited_tool" })
    request_headers = headers.merge("HTTP_MCP_NAME" => "limited_tool")
    post "/mcp", params: request_payload.to_json, headers: request_headers
    expect(response.status).to eq(200)

    io = StringIO.new
    Scheduler::Defer.capture_later do
      post "/mcp",
           params: request_payload.to_json,
           headers: request_headers,
           env: {
             "rack.hijack" => -> { io },
           }
      expect(response.status).to eq(418)
    end
    expect(io.string).to start_with("HTTP/1.1 429")
    expect(io.string.downcase).to include("retry-after:")
    expect(JSON.parse(io.string.split("\r\n\r\n", 2).last).dig("error", "message")).to eq(
      "Rate limit exceeded",
    )
    expect(McpAuditLog.last.outcome).to eq("rate_limited")
  end

  it "filters hidden private-message content before paginating for MCP participants" do
    participant = Fabricate(:user)
    author = Fabricate(:user)
    message = Fabricate(:private_message_post, user: author, recipient: participant)
    hidden_post =
      Fabricate(
        :post,
        topic: message.topic,
        user: author,
        hidden: true,
        raw: "Restricted PM content",
      )
    visible_post = Fabricate(:post, topic: message.topic, user: author)
    trailing_hidden_post =
      Fabricate(
        :post,
        topic: message.topic,
        user: author,
        hidden: true,
        raw: "Further restricted content",
      )
    tool_name = "discourse_read_private_message"
    McpPrimitive.create!(kind: "tool", identifier: tool_name, enabled: true)
    group = Fabricate(:group)
    group.add(participant)
    group.add(author)
    McpGroupScope.create!(group: group, scope: "mcp:private-messages:read")

    [participant, author, admin].each do |viewer|
      grant =
        DiscourseMcp::OAuth::AuthorizationGrant.create!(
          user: viewer,
          client: client,
          redirect_uri: client.redirect_uris.first,
          requested_scopes: %w[mcp:profile:read mcp:private-messages:read],
        )
      token = McpOauthAccessToken.issue!(authorization: grant)
      read_payload =
        payload.deep_merge(
          params: {
            name: tool_name,
            arguments: {
              topic_id: message.topic_id,
              start_post_number: hidden_post.post_number,
              post_limit: 1,
            },
          },
        )

      post "/mcp",
           params: read_payload.to_json,
           headers:
             headers.merge("HTTP_AUTHORIZATION" => "Bearer #{token}", "HTTP_MCP_NAME" => tool_name)

      expect(response.status).to eq(200)
      result = response.parsed_body.fetch("result").fetch("structuredContent")
      expected_post = viewer == participant ? visible_post : hidden_post
      if viewer == participant
        expect(response.body).not_to include(hidden_post.raw, trailing_hidden_post.raw)
      end
      expect(result.fetch("posts").pluck("id")).to eq([expected_post.id])
      expect(result.fetch("posts").sole.fetch("raw")).to eq(expected_post.raw)
      expect(result.fetch("meta")).to include("returned" => 1, "has_more" => viewer != participant)
    end
  end

  it "returns a structured internal error when a tool unexpectedly fails" do
    failure_message = "private implementation failure"
    primitive = DiscourseMcp.registry.find(:tool, "discourse_current_user_get")
    primitive.implementation.stubs(:call).raises(StandardError, failure_message)

    post "/mcp", params: payload.to_json, headers: headers

    expect(response.status).to eq(500)
    expect(response.parsed_body).to eq(
      "jsonrpc" => "2.0",
      "id" => payload[:id],
      "error" => {
        "code" => -32_603,
        "message" => "Internal error",
      },
    )
    expect(response.body).not_to include(failure_message)
  end

  context "when login is required" do
    before { SiteSetting.login_required = true }

    it "lists tools using a bearer token without a browser session" do
      list_payload = payload.merge(method: "tools/list", params: payload[:params].slice(:_meta))
      list_headers = headers.except("HTTP_MCP_NAME").merge("HTTP_MCP_METHOD" => "tools/list")

      post "/mcp", params: list_payload.to_json, headers: list_headers

      expect(response.status).to eq(200)
      expect(response.parsed_body.dig("result", "tools").pluck("name")).to contain_exactly(
        "discourse_current_user_get",
      )
    end

    it "calls tools using a bearer token without a browser session" do
      post "/mcp", params: payload.to_json, headers: headers

      expect(response.status).to eq(200)
      expect(response.parsed_body.dig("result", "structuredContent", "username")).to eq(
        admin.username,
      )
    end

    it "challenges requests without a bearer token even with a browser session" do
      sign_in(admin)

      post "/mcp", params: payload.to_json, headers: headers.except("HTTP_AUTHORIZATION")

      expect(response.status).to eq(401)
      expect(response.headers["WWW-Authenticate"]).to eq(
        %(Bearer resource_metadata="#{DiscourseMcp.protected_resource_metadata_url}"),
      )
    end

    it "challenges anonymous requests without a bearer token" do
      post "/mcp", params: payload.to_json, headers: headers.except("HTTP_AUTHORIZATION")

      expect(response.status).to eq(401)
      expect(response.headers["WWW-Authenticate"]).to eq(
        %(Bearer resource_metadata="#{DiscourseMcp.protected_resource_metadata_url}"),
      )
    end

    it "rejects invalid bearer tokens" do
      post "/mcp",
           params: payload.to_json,
           headers: headers.merge("HTTP_AUTHORIZATION" => "Bearer invalid")

      expect(response.status).to eq(401)
      expect(response.headers["WWW-Authenticate"]).to include('error="invalid_token"')
    end

    it "returns not found when MCP is disabled" do
      access_token
      SiteSetting.mcp_server_enabled = false

      post "/mcp", params: payload.to_json, headers: headers

      expect(response.status).to eq(404)
    end
  end

  it "directs unauthenticated clients to resource metadata for scope selection" do
    post "/mcp", params: payload.to_json, headers: headers.except("HTTP_AUTHORIZATION")

    expect(response.status).to eq(401)
    expect(response.headers["WWW-Authenticate"]).to eq(
      %(Bearer resource_metadata="#{DiscourseMcp.protected_resource_metadata_url}"),
    )
    expect(response.parsed_body.dig("error", "code")).to eq(-32_001)
  end

  it "rejects an invalid bearer credential with an RFC 6750 error" do
    post "/mcp",
         params: payload.to_json,
         headers: headers.merge("HTTP_AUTHORIZATION" => "bearer invalid")

    expect(response.status).to eq(401)
    expect(response.headers["WWW-Authenticate"]).to include('error="invalid_token"')
  end

  it "returns an OAuth insufficient-scope challenge for an exposed tool" do
    SiteSetting.login_required = true
    McpPrimitive.create!(kind: "tool", identifier: "discourse_read_post", enabled: true)
    scoped_payload =
      payload.deep_merge(
        method: "tools/call",
        params: {
          name: "discourse_read_post",
          arguments: {
            post_id: 1,
          },
        },
      )
    scoped_headers = headers.merge("HTTP_MCP_NAME" => "discourse_read_post")

    post "/mcp", params: scoped_payload.to_json, headers: scoped_headers

    expect(response.status).to eq(403)
    expect(response.headers["WWW-Authenticate"]).to include(
      'error="insufficient_scope"',
      'scope="mcp:content:read"',
    )
  end

  it "does not allow content-write access to update a profile" do
    McpPrimitive.create!(kind: "tool", identifier: "discourse_update_user", enabled: true)
    scoped_payload =
      payload.deep_merge(
        params: {
          name: "discourse_update_user",
          arguments: {
            username: admin.username,
            bio_raw: "Changed without profile access",
          },
        },
      )
    scoped_headers = headers.merge("HTTP_MCP_NAME" => "discourse_update_user")
    content_write_authorization =
      DiscourseMcp::OAuth::AuthorizationGrant.create!(
        user: admin,
        client:,
        redirect_uri: client.redirect_uris.first,
        requested_scopes: %w[mcp:profile:read mcp:content:write],
      )
    content_write_token = McpOauthAccessToken.issue!(authorization: content_write_authorization)
    scoped_headers["HTTP_AUTHORIZATION"] = "Bearer #{content_write_token}"

    post "/mcp", params: scoped_payload.to_json, headers: scoped_headers

    expect(response.status).to eq(403)
    expect(response.headers["WWW-Authenticate"]).to include(
      'error="insufficient_scope"',
      'scope="mcp:profile:write"',
    )
    expect(admin.user_profile.reload.bio_raw).not_to eq("Changed without profile access")
  end

  it "omits submitted values from prompt validation errors" do
    McpPrimitive.create!(kind: "prompt", identifier: "discourse.draft_reply", enabled: true)
    prompt_headers = classic_headers
    prompt_authorization =
      DiscourseMcp::OAuth::AuthorizationGrant.create!(
        user: admin,
        client:,
        redirect_uri: client.redirect_uris.first,
        requested_scopes: [DiscourseMcp::INITIAL_SCOPE, DiscourseMcp::Scopes::CONTENT_READ],
      )
    prompt_token = McpOauthAccessToken.issue!(authorization: prompt_authorization)
    instructions = "Confidential draft instructions"

    post "/mcp",
         params: {
           jsonrpc: "2.0",
           id: 1,
           method: "prompts/get",
           params: {
             name: "discourse.draft_reply",
             arguments: {
               instructions:,
             },
           },
         }.to_json,
         headers: prompt_headers.merge("HTTP_AUTHORIZATION" => "Bearer #{prompt_token}")

    expect(response.status).to eq(400)
    expect(response.parsed_body.dig("error", "code")).to eq(-32_602)
    expect(response.parsed_body.dig("error", "data", "errors")).to contain_exactly(
      "type" => "required",
      "data_pointer" => "",
      "schema_pointer" => "",
    )
    expect(response.body).not_to include(instructions)
  end

  it "negotiates a compatible protocol through the standard initialize request" do
    post "/mcp",
         params: initialize_payload.to_json,
         headers: classic_headers.except("HTTP_MCP_PROTOCOL_VERSION")

    expect(response.status).to eq(200)
    expect(response.parsed_body.dig("result", "protocolVersion")).to eq(
      DiscourseMcp::LEGACY_PROTOCOL_VERSION,
    )
    expect(response.parsed_body.dig("result", "serverInfo", "name")).to eq("discourse")
    expect(response.parsed_body.dig("result", "capabilities", "tools")).to eq(
      "listChanged" => false,
    )
  end

  context "when a bot's admin role has passed its deadline" do
    fab!(:bot)

    let(:authorization) do
      DiscourseMcp::OAuth::AuthorizationGrant.create!(
        user: bot,
        client:,
        redirect_uri: client.redirect_uris.first,
        requested_scopes: %w[mcp:profile:read],
      )
    end

    before do
      bot.grant_admin!
      bot.bot_role_grants.create!(
        role: :admin,
        timeframe: "day",
        granted_by: admin,
        expires_at: 1.minute.from_now,
      )
      access_token
      McpGroupScope.create!(
        group_id: Group::AUTO_GROUPS[:logged_in_users],
        scope: DiscourseMcp::Scopes::PROFILE_READ,
      )

      registry = DiscourseMcp::Registry.new
      registry.register_tool(
        "acting_admin_check",
        title: "Acting admin check",
        description: "Reports whether the tool guardian is an admin",
        required_scopes: [DiscourseMcp::Scopes::PROFILE_READ],
        implementation: ->(arguments:, request_context:) do
          DiscourseMcp::ToolHelpers.text_and_structured(admin: request_context.guardian.is_admin?)
        end,
      )
      allow(DiscourseMcp).to receive(:registry).and_return(registry)
      McpPrimitive.create!(kind: "tool", identifier: "acting_admin_check", enabled: true)

      freeze_time 2.minutes.from_now
    end

    it "removes the role before the tool runs" do
      post "/mcp",
           params: payload.deep_merge(params: { name: "acting_admin_check" }).to_json,
           headers: headers.merge("HTTP_MCP_NAME" => "acting_admin_check")

      expect(response.status).to eq(200)
      expect(response.parsed_body.dig("result", "structuredContent", "admin")).to eq(false)
      expect(bot.reload).not_to be_admin
      expect(bot.bot_role_grants).to be_empty
    end

    it "returns an MCP authorization error when the role cannot be removed" do
      allow(BotRoleGrant).to receive(:enforce_for_request!).and_call_original
      allow(BotRoleGrant).to receive(:enforce_for_request!).with(bot).and_raise(
        Discourse::InvalidAccess,
      )

      post "/mcp",
           params: payload.deep_merge(params: { name: "acting_admin_check" }).to_json,
           headers: headers.merge("HTTP_MCP_NAME" => "acting_admin_check")

      expect(response.status).to eq(401)
      expect(response.parsed_body.dig("error", "code")).to eq(-32_001)
      expect(response.headers["WWW-Authenticate"]).to include('error="invalid_token"')
      expect(bot.reload).to be_admin
    end
  end

  describe "server instructions" do
    def initialize_with(scopes)
      grant =
        DiscourseMcp::OAuth::AuthorizationGrant.create!(
          user: admin,
          client: client,
          redirect_uri: client.redirect_uris.first,
          requested_scopes: scopes,
        )
      token = McpOauthAccessToken.issue!(authorization: grant)
      post "/mcp",
           params: initialize_payload.to_json,
           headers: {
             "HTTP_AUTHORIZATION" => "Bearer #{token}",
             "CONTENT_TYPE" => "application/json",
             "HTTP_ACCEPT" => "application/json, text/event-stream",
           }
      expect(response.status).to eq(200)
      response.parsed_body.dig("result", "instructions")
    end

    before do
      McpPrimitive.create!(kind: "tool", identifier: "discourse_get_setup_guide", enabled: true)
    end

    let(:setup_guide_instructions) do
      I18n.t("mcp.setup_guide_instructions", tool: "discourse_get_setup_guide")
    end

    it "points to the setup guide when the connection can use it" do
      expect(initialize_with(%w[mcp:profile:read mcp:site-settings:read])).to eq(
        setup_guide_instructions,
      )
    end

    it "uses the site's wording for the pointer" do
      TranslationOverride.upsert!("en", "mcp.setup_guide_instructions", "Start with %{tool}.")

      expect(initialize_with(%w[mcp:profile:read mcp:site-settings:read])).to eq(
        "Start with discourse_get_setup_guide.",
      )
    end

    it "adds the instructions the site's admins wrote" do
      SiteSetting.mcp_server_instructions = "Write in a friendly tone."

      expect(initialize_with(%w[mcp:profile:read mcp:site-settings:read])).to eq(
        "#{setup_guide_instructions}\n\nWrite in a friendly tone.",
      )
    end

    it "leaves the setup guide out when the connection can't use it" do
      expect(initialize_with(%w[mcp:profile:read])).to be_nil
    end
  end

  it "keeps legacy initialization on the classic protocol for an unsupported version" do
    unsupported_initialize_payload =
      initialize_payload.deep_merge(params: { protocolVersion: "2025-06-18" })

    post "/mcp",
         params: unsupported_initialize_payload.to_json,
         headers: classic_headers.except("HTTP_MCP_PROTOCOL_VERSION")

    expect(response.status).to eq(200)
    expect(response.parsed_body.dig("result", "protocolVersion")).to eq(
      DiscourseMcp::LEGACY_PROTOCOL_VERSION,
    )
  end

  it "accepts compatible stateless requests without dated request metadata" do
    notification = { jsonrpc: "2.0", method: "notifications/initialized" }
    post "/mcp", params: notification.to_json, headers: classic_headers
    expect(response.status).to eq(202)
    expect(response.body).to be_blank

    list_request = { jsonrpc: "2.0", id: 1, method: "tools/list", params: {} }
    post "/mcp", params: list_request.to_json, headers: classic_headers

    expect(response.status).to eq(200)
    expect(response.parsed_body.dig("result", "tools")).to be_an(Array)
  end

  it "lists tools with underscore-only names" do
    list_request = { jsonrpc: "2.0", id: 1, method: "tools/list", params: {} }

    post "/mcp", params: list_request.to_json, headers: classic_headers

    tools = response.parsed_body.dig("result", "tools")
    tool_names = tools.pluck("name")
    expect(tool_names).to include("discourse_current_user_get")
    expect(tool_names).to all(match(/\A[A-Za-z0-9_]+\z/))
    expect(tools).to all(include("outputSchema" => include("type" => "object")))
  end

  it "uses the server-wide cache TTL setting for cacheable responses" do
    SiteSetting.mcp_cache_ttl_ms = 12_345
    discover_payload =
      payload.deep_merge(
        method: "server/discover",
        params: {
          _meta: {
            "io.modelcontextprotocol/protocolVersion" => DiscourseMcp::PROTOCOL_VERSION,
            "io.modelcontextprotocol/clientCapabilities" => {
            },
          },
        },
      )
    discover_headers = headers.except("HTTP_MCP_NAME").merge("HTTP_MCP_METHOD" => "server/discover")

    post "/mcp", params: discover_payload.to_json, headers: discover_headers

    expect(response.status).to eq(200)
    expect(response.parsed_body.dig("result", "ttlMs")).to eq(12_345)
  end

  it "executes a stateless dated-protocol tool request" do
    post "/mcp", params: payload.to_json, headers: headers

    expect(response.status).to eq(200)
    expect(response.parsed_body.dig("result", "structuredContent", "username")).to eq(
      admin.username,
    )
    expect(response.parsed_body.dig("result", "resultType")).to eq("complete")
  end

  it "records tool calls with long JSON-RPC request IDs" do
    request_id = "a" * 256

    expect do
      post "/mcp", params: payload.merge(id: request_id).to_json, headers: headers
    end.to change(McpAuditLog, :count).by(1)

    expect(response.status).to eq(200)
    expect(McpAuditLog.last.request_id).to eq(request_id)
  end

  it "records at most one rate-limit audit event per client each minute" do
    freeze_time
    SiteSetting.mcp_global_rate_limit_per_minute = 10
    RateLimiter.enable

    12.times { post "/mcp", params: payload.to_json, headers: headers }

    expect(response.status).to eq(429)
    expect(McpAuditLog.where(outcome: "rate_limited").count).to eq(1)
  end
end
