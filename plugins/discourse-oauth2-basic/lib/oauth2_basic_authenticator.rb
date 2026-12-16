# frozen_string_literal: true

require_relative "oauth2_faraday_formatter"

class OAuth2BasicAuthenticator < Auth::ManagedAuthenticator
  def name
    "oauth2_basic"
  end

  def enable_setting
    :oauth2_enabled
  end

  def required_settings
    %i[oauth2_client_id oauth2_authorize_url oauth2_token_url]
  end

  def can_revoke?
    SiteSetting.oauth2_allow_association_change
  end

  def can_connect_existing_user?
    SiteSetting.oauth2_allow_association_change
  end

  def provides_groups?
    SiteSetting.oauth2_json_groups_path.present?
  end

  def register_middleware(omniauth)
    omniauth.provider :oauth2_basic,
                      name: name,
                      setup:
                        lambda { |env|
                          opts = env["omniauth.strategy"].options
                          opts[:client_id] = SiteSetting.oauth2_client_id
                          opts[:client_secret] = SiteSetting.oauth2_client_secret
                          opts[:provider_ignores_state] = SiteSetting.oauth2_disable_csrf
                          opts[:client_options] = {
                            authorize_url: SiteSetting.oauth2_authorize_url,
                            token_url: SiteSetting.oauth2_token_url,
                            token_method: SiteSetting.oauth2_token_url_method.downcase.to_sym,
                            connection_opts: {
                              request: {
                                timeout: request_timeout_seconds,
                              },
                            },
                          }
                          opts[:authorize_options] = SiteSetting
                            .oauth2_authorize_options
                            .split("|")
                            .map(&:to_sym)

                          if SiteSetting.oauth2_authorize_signup_url.present? &&
                               ActionDispatch::Request.new(env).params["signup"].present?
                            opts[:client_options][
                              :authorize_url
                            ] = SiteSetting.oauth2_authorize_signup_url
                          end

                          if SiteSetting.oauth2_send_auth_header? &&
                               SiteSetting.oauth2_send_auth_body?
                            # For maximum compatibility we include both header and body auth by default
                            # This is a little unusual, and utilising multiple authentication methods
                            # is technically disallowed by the spec (RFC2749 Section 5.2)
                            opts[:client_options][:auth_scheme] = :request_body
                            opts[:token_params] = {
                              headers: {
                                "Authorization" => basic_auth_header,
                              },
                            }
                          elsif SiteSetting.oauth2_send_auth_header?
                            opts[:client_options][:auth_scheme] = :basic_auth
                          else
                            opts[:client_options][:auth_scheme] = :request_body
                          end

                          if SiteSetting.oauth2_scope.present?
                            opts[:scope] = SiteSetting.oauth2_scope
                          end

                          opts[:client_options][:connection_build] = lambda do |builder|
                            if SiteSetting.oauth2_debug_auth && defined?(OAuth2FaradayFormatter)
                              builder.response :logger,
                                               Rails.logger,
                                               { bodies: true, formatter: OAuth2FaradayFormatter }
                            end

                            builder.request :url_encoded # form-encode POST params
                            builder.adapter FinalDestination::FaradayAdapter,
                                            allow_custom_ports: true # make requests with FinalDestination::HTTP
                          end
                        }
  end

  def basic_auth_header
    "Basic " +
      Base64.strict_encode64("#{SiteSetting.oauth2_client_id}:#{SiteSetting.oauth2_client_secret}")
  end

  def walk_path(fragment, segments, seg_index = 0)
    first_seg = segments[seg_index]
    return if first_seg.blank? || fragment.blank?
    return nil unless fragment.is_a?(Hash) || fragment.is_a?(Array)
    first_seg = segments[seg_index].scan(/([\d+])/).length > 0 ? first_seg.split("[")[0] : first_seg
    if fragment.is_a?(Hash)
      deref = fragment[first_seg]
    else
      array_index = 0
      if (seg_index > 0)
        last_index = segments[seg_index - 1].scan(/([\d+])/).flatten() || [0]
        array_index = last_index.length > 0 ? last_index[0].to_i : 0
      end
      if fragment.any? && fragment.length >= array_index - 1
        deref = fragment[array_index][first_seg]
      else
        deref = nil
      end
    end

    if deref.blank? || seg_index == segments.size - 1
      deref
    else
      seg_index += 1
      walk_path(deref, segments, seg_index)
    end
  end

  def json_walk(result, user_json, prop, custom_path: nil)
    path = custom_path || SiteSetting.public_send("oauth2_json_#{prop}_path")
    if path.present?
      #this.[].that is the same as this.that, allows for both this[0].that and this.[0].that path styles
      path = path.gsub(".[].", ".").gsub(".[", "[")
      segments = parse_segments(path)
      val = walk_path(user_json, segments)
      # [] should be nil, false should be false
      result[prop] = val.presence || (val == [] ? nil : val)
    end
  end

  def groups_from(user_json)
    path = SiteSetting.oauth2_json_groups_path
    expanded = path.gsub(".[].", ".").gsub(".[", "[")
    value = walk_path(user_json, parse_segments(expanded))

    if value.is_a?(Array)
      value
    elsif value.present?
      log("groups path '#{path}' did not resolve to an array (got #{value.class})")
      []
    else
      log("groups path '#{path}' did not resolve to anything")
      []
    end
  end

  def user_field_values_from(user_json)
    mappings = JSON.parse(SiteSetting.oauth2_user_field_mappings.presence || "[]")
    return {} if mappings.blank?

    mappings.each_with_object({}) do |mapping, hash|
      path = mapping["path"].to_s
      field_id = mapping["user_field_id"]
      next if path.blank? || field_id.blank?

      expanded = path.gsub(".[].", ".").gsub(".[", "[")
      value = walk_path(user_json, parse_segments(expanded))
      next if value.nil?

      hash[field_id.to_s] = value.is_a?(Array) ? value.join(",") : value.to_s
    end
  rescue JSON::ParserError
    {}
  end

  def parse_segments(path)
    segments = [+""]
    quoted = false
    escaped = false

    path
      .split("")
      .each do |char|
        next_char_escaped = false
        if !escaped && (char == '"')
          quoted = !quoted
        elsif !escaped && !quoted && (char == ".")
          segments.append +""
        elsif !escaped && (char == '\\')
          next_char_escaped = true
        else
          segments.last << char
        end
        escaped = next_char_escaped
      end

    segments
  end

  def log(info)
    Rails.logger.warn("OAuth2 Debugging: #{info}") if SiteSetting.oauth2_debug_auth
  end

  def fetch_user_details(token, id)
    user_json_url = SiteSetting.oauth2_user_json_url.sub(":token", token.to_s).sub(":id", id.to_s)
    user_json_log_url = OAuth2LogRedactor.url(user_json_url, sensitive_values: [token, id])
    user_json_method = SiteSetting.oauth2_user_json_url_method.downcase.to_sym

    bearer_token = "Bearer #{token}"
    headers = { "Authorization" => bearer_token, "Accept" => "application/json" }

    log <<-LOG
      user_json request: #{user_json_method} #{user_json_log_url}

      request headers: #{OAuth2LogRedactor.headers(headers)}
    LOG

    begin
      uri = URI(user_json_url)
      user_json_response =
        FinalDestination::HTTP.start(
          uri.hostname,
          uri.port,
          use_ssl: uri.is_a?(URI::HTTPS),
          allow_custom_ports: true,
          total_timeout: request_timeout_seconds,
          read_timeout: request_timeout_seconds,
        ) { |http| http.send_request(user_json_method.to_s.upcase, uri.request_uri, nil, headers) }
    rescue FinalDestination::RequestError => e
      failure_detail = e.is_a?(Timeout::Error) ? "timed out" : "failed"
      Rails.logger.warn(
        "OAuth2 Basic: user_json request to #{user_json_log_url} #{failure_detail}: #{e.class}",
      )
      return nil
    end

    log <<-LOG
      user_json response: #{user_json_response.code.to_i}

      response body:
      #{OAuth2LogRedactor::OMITTED}
    LOG

    if user_json_response.code.to_i == 200
      user_json = JSON.parse(user_json_response.body)

      log("user_json parsed successfully")

      result = {}
      if user_json.present?
        json_walk(result, user_json, :user_id)
        json_walk(result, user_json, :username)
        json_walk(result, user_json, :name)
        json_walk(result, user_json, :email)
        json_walk(result, user_json, :email_verified)
        json_walk(result, user_json, :avatar)

        DiscoursePluginRegistry.oauth2_basic_additional_json_paths.each do |detail|
          prop = "extra:#{detail}"
          json_walk(result, user_json, prop, custom_path: detail)
        end

        result[:user_field_values] = user_field_values_from(user_json)
        result[:groups] = groups_from(user_json) if provides_groups?
      end
      result
    else
      nil
    end
  end

  def primary_email_verified?(auth)
    return true if SiteSetting.oauth2_email_verified

    email_verified = auth["info"]["email_verified"]
    email_verified == true || (email_verified.is_a?(String) && email_verified.downcase == "true")
  end

  def always_update_user_email?
    SiteSetting.oauth2_overrides_email
  end

  def after_authenticate(auth, existing_account: nil)
    log <<-LOG
      after_authenticate response:

      credentials: #{OAuth2LogRedactor::FILTERED}

      uid: #{OAuth2LogRedactor::FILTERED}

      info: #{OAuth2LogRedactor::FILTERED}

      extra: #{OAuth2LogRedactor::FILTERED}
    LOG

    if SiteSetting.oauth2_fetch_user_details? && SiteSetting.oauth2_user_json_url.present?
      if fetched_user_details = fetch_user_details(auth["credentials"]["token"], auth["uid"])
        auth["uid"] = fetched_user_details[:user_id] if fetched_user_details[:user_id]
        auth["info"]["nickname"] = fetched_user_details[:username] if fetched_user_details[
          :username
        ]
        auth["info"]["image"] = fetched_user_details[:avatar] if fetched_user_details[:avatar]
        %w[name email email_verified].each do |property|
          auth["info"][property] = fetched_user_details[property.to_sym] if fetched_user_details[
            property.to_sym
          ]
        end

        DiscoursePluginRegistry.oauth2_basic_additional_json_paths.each do |detail|
          auth["extra"][detail] = fetched_user_details["extra:#{detail}"]
        end

        DiscoursePluginRegistry.oauth2_basic_required_json_paths.each do |x|
          if fetched_user_details[x[:path]] != x[:required_value]
            result = Auth::Result.new
            result.failed = true
            result.failed_reason = x[:error_message]
            return result
          end
        end
      else
        result = Auth::Result.new
        result.failed = true
        result.failed_reason = I18n.t("login.authenticator_error_fetch_user_details")
        return result
      end
    end

    result = super(auth, existing_account: existing_account)
    if fetched_user_details
      result.user_field_values = fetched_user_details[:user_field_values]
      if provides_groups?
        groups = fetched_user_details[:groups] || []
        result.associated_groups = groups.map { |g| { id: g, name: g } }
      end
    end
    result
  end

  def request_timeout_seconds
    GlobalSetting.oauth2_request_timeout_seconds
  end
end
