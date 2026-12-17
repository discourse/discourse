# frozen_string_literal: true

class McpController < ApplicationController
  DEFERRED_INFLIGHT_TTL_SECONDS = 60
  DEFERRED_INFLIGHT_RETRY_AFTER_SECONDS = 1
  RELEASE_DEFERRED_SLOT_SCRIPT = DiscourseRedis::EvalHelper.new <<~LUA
    if redis.call("get", KEYS[1]) == ARGV[1] then
      return redis.call("del", KEYS[1])
    else
      return 0
    end
  LUA
  private_constant :DEFERRED_INFLIGHT_TTL_SECONDS,
                   :DEFERRED_INFLIGHT_RETRY_AFTER_SECONDS,
                   :RELEASE_DEFERRED_SLOT_SCRIPT

  skip_before_action :check_xhr,
                     :preload_json,
                     :verify_authenticity_token,
                     :redirect_to_login_if_required
  before_action :ensure_mcp_enabled
  before_action :validate_origin

  def create
    if !request.media_type.to_s.casecmp?("application/json")
      return(
        render json: jsonrpc_error(nil, -32_600, "Content-Type must be application/json"),
               status: :unsupported_media_type
      )
    end
    accept = request.headers["Accept"].to_s
    if !accept.include?("application/json") || !accept.include?("text/event-stream")
      return(
        render json:
                 jsonrpc_error(
                   nil,
                   -32_600,
                   "Accept must include application/json and text/event-stream",
                 ),
               status: :not_acceptable
      )
    end

    request_context = DiscourseMcp::Authenticator.new(request).authenticate!
    enforce_rate_limits!(request_context)
    raw_payload = request.body.read(SiteSetting.mcp_max_request_bytes + 1) || ""
    if raw_payload.bytesize > SiteSetting.mcp_max_request_bytes
      return(
        render json: jsonrpc_error(nil, -32_600, "Request too large"), status: :payload_too_large
      )
    end

    payload = JSON.parse(raw_payload)
<<<<<<< refs/backport/target
=======
    if deferred_tool_call?(payload, request_context)
      enqueue_deferred_tool_call(payload:, request_context:)
    else
      render_mcp_response(payload, request_context:)
    end
  rescue RateLimiter::LimitExceeded => error
    render_rate_limit_error(error, request_context)
  rescue JSON::ParserError
    render json: jsonrpc_error(nil, -32_700, "Parse error"), status: :bad_request
  rescue DiscourseMcp::AuthenticationError => error
    render_authentication_error(error)
  end

  def method_not_allowed
    head :method_not_allowed, allow: "POST"
  end

  private

  def deferred_tool_call?(payload, request_context)
    return false unless payload.is_a?(Hash) && payload["method"] == "tools/call"
    params = payload["params"]
    return false unless params.is_a?(Hash) && params["name"].is_a?(String)

    primitive = DiscourseMcp.registry.find(:tool, params["name"])
    primitive&.deferred? &&
      DiscourseMcp::Catalog.new(request_context:).find(:tool, primitive.identifier).present?
  end

  def render_mcp_response(payload, request_context: nil)
    request_context ||= DiscourseMcp::Authenticator.new(request).authenticate!
>>>>>>> refs/backport/source
    mcp_response =
      DiscourseMcp::Server.new(request: request, request_context: request_context).call(payload)
    mcp_response.headers.each { |name, value| response.set_header(name, value) }
    return head mcp_response.http_status if mcp_response.body.nil?

    encoded_response = JSON.generate(mcp_response.body)
    if encoded_response.bytesize > SiteSetting.mcp_max_response_bytes
      return(
        render json: jsonrpc_error(payload["id"], -32_603, "Response too large"),
               status: :internal_server_error
      )
    end

    render json: encoded_response, status: mcp_response.http_status
  rescue RateLimiter::LimitExceeded => error
<<<<<<< refs/backport/target
=======
    render_rate_limit_error(error, request_context)
  rescue DiscourseMcp::AuthenticationError => error
    render_authentication_error(error)
  end

  def enqueue_deferred_tool_call(payload:, request_context:)
    slot_key = deferred_slot_key(request_context.user_id)
    token = SecureRandom.hex(16)
    if !Discourse.redis.set(slot_key, token, nx: true, ex: DEFERRED_INFLIGHT_TTL_SECONDS)
      return(
        render_rate_limited(
          retry_after_seconds: DEFERRED_INFLIGHT_RETRY_AFTER_SECONDS,
          request_context:,
        )
      )
    end

    handed_off = false
    begin
      hijack(user_id: request_context.user_id) do
        render_mcp_response(payload)
      ensure
        release_deferred_slot(slot_key:, token:)
      end
      handed_off = response.status == 418
    ensure
      release_deferred_slot(slot_key:, token:) if !handed_off
    end
  end

  def deferred_slot_key(user_id)
    "mcp-deferred-inflight:#{user_id}"
  end

  def release_deferred_slot(slot_key:, token:)
    namespaced_key =
      (
        if Discourse.redis.respond_to?(:namespace_key)
          Discourse.redis.namespace_key(slot_key)
        else
          slot_key
        end
      )
    RELEASE_DEFERRED_SLOT_SCRIPT.eval(Discourse.redis, [namespaced_key], [token])
  end

  def render_rate_limit_error(error, request_context)
    render_rate_limited(retry_after_seconds: error.available_in, request_context:)
  end

  def render_rate_limited(retry_after_seconds:, request_context:)
>>>>>>> refs/backport/source
    record_rate_limited_audit(request_context)
    response.set_header("Retry-After", retry_after_seconds.to_s)
    render json: jsonrpc_error(nil, -32_000, "Rate limit exceeded"), status: :too_many_requests
  rescue JSON::ParserError
    render json: jsonrpc_error(nil, -32_700, "Parse error"), status: :bad_request
  rescue DiscourseMcp::AuthenticationError => error
    response.set_header(
      "WWW-Authenticate",
      DiscourseMcp::Authenticator.challenge(error: error.oauth_error),
    )
    render json: jsonrpc_error(nil, -32_001, "Authorization required"), status: :unauthorized
  end

  def method_not_allowed
    head :method_not_allowed, allow: "POST"
  end

  private

  def enforce_rate_limits!(request_context)
    limit = SiteSetting.mcp_global_rate_limit_per_minute
    RateLimiter.new(
      request_context.user,
      "mcp-client-#{request_context.oauth_client_id}",
      limit,
      1.minute,
      apply_limit_to_staff: true,
    ).performed!
    RateLimiter.new(
      nil,
      "mcp-ip-#{request.remote_ip}",
      limit,
      1.minute,
      apply_limit_to_staff: true,
    ).performed!
  end

  def record_rate_limited_audit(request_context)
    bucket_at = Time.zone.now.beginning_of_minute
    audit_key =
      "mcp-rate-limit-audit:#{request_context&.user_id}:#{request_context&.oauth_client_id}:#{bucket_at.to_i}"
    return if !Discourse.redis.set(audit_key, "1", nx: true, ex: 2.minutes.to_i)

    McpAuditLog.create!(
      occurred_at: Time.zone.now,
      bucket_at:,
      user_id: request_context&.user_id,
      mcp_oauth_client_id: request_context&.oauth_client_id,
      outcome: "rate_limited",
      http_status: 429,
    )
  rescue StandardError => error
    Discourse.warn_exception(error, message: "MCP audit record failed")
  end

  def ensure_mcp_enabled
    raise Discourse::NotFound if !SiteSetting.mcp_server_enabled
  end

  def validate_origin
    origin = request.headers["Origin"]
    return if origin.blank?

    actual = URI.parse(origin)
    expected = URI.parse(DiscourseMcp.issuer)
    if actual.path.blank? && actual.userinfo.blank? &&
         [actual.scheme, actual.host, actual.port] ==
           [expected.scheme, expected.host, expected.port]
      return
    end

    render json: jsonrpc_error(nil, -32_001, "Invalid Origin"), status: :forbidden
  rescue URI::InvalidURIError
    render json: jsonrpc_error(nil, -32_001, "Invalid Origin"), status: :forbidden
  end

  def jsonrpc_error(id, code, message)
    { jsonrpc: "2.0", id: id, error: { code: code, message: message } }
  end
end
