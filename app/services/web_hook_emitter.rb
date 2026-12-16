# frozen_string_literal: true

class WebHookEmitter
  REQUEST_TIMEOUT = 20

  def initialize(webhook, webhook_event)
    @webhook = webhook
    @webhook_event = webhook_event
  end

  def emit!(headers:, body:)
    headers =
      DiscoursePluginRegistry.apply_modifier(:web_hook_event_headers, headers, body, @webhook_event)

    ssl_opts = { verify: @webhook.verify_certificate }
    ssl_opts =
      DiscoursePluginRegistry.apply_modifier(:web_hook_event_ssl_opts, ssl_opts, @webhook_event) ||
        {}
    connection_opts = ssl_opts.slice(:ca_file, :ca_path, :cert_store, :verify_mode)
    connection_opts[:cert] = ssl_opts[:client_cert] if ssl_opts[:client_cert]
    connection_opts[:key] = ssl_opts[:client_key] if ssl_opts[:client_key]
    if ssl_opts[:verify] == false
      connection_opts[:allow_unverified_tls] = true
      connection_opts[:verify_mode] = OpenSSL::SSL::VERIFY_NONE # rubocop:disable Discourse/NoTlsVerificationBypass because admins opt out per webhook
    end

    start = Process.clock_gettime(Process::CLOCK_MONOTONIC, :millisecond)
    error = nil
    response = nil
    begin
      uri = URI(@webhook.payload_url.strip)
      response =
        FinalDestination::HTTP.start(
          uri.hostname,
          uri.port,
          use_ssl: uri.is_a?(URI::HTTPS),
          allow_custom_ports: true,
          read_timeout: REQUEST_TIMEOUT,
          total_timeout: REQUEST_TIMEOUT,
          **connection_opts,
        ) { |http| http.post(uri.request_uri, body, headers) }
    rescue => e
      error = e
    end
    duration = Process.clock_gettime(Process::CLOCK_MONOTONIC, :millisecond) - start
    event_update_args = { headers: MultiJson.dump(headers), duration: duration }
    if response
      event_update_args[:response_headers] = MultiJson.dump(response.each_header.to_h)
      event_update_args[:response_body] = response.body
      event_update_args[:status] = response.code.to_i
    else
      event_update_args[:status] = -1
      message =
        if error.is_a?(FinalDestination::SSRFError)
          I18n.t("webhooks.payload_url.blocked_or_internal")
        else
          error.class.name
        end
      event_update_args[:response_headers] = MultiJson.dump(error: message)
    end
    @webhook_event.update!(**event_update_args)
    response
  end
end
