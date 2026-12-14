# frozen_string_literal: true

require "stringio"
require "tempfile"

module Middleware
  class RequestLimits
    MAX_PATH_BYTES = 4_096
    MAX_PATH_SEPARATORS = 64
    MAX_QUERY_BYTES = 32_768
    MAX_BEACON_BODY_BYTES = 32_768
    STREAM_READ_CHUNK_BYTES = 16_384
    DEFAULT_MAX_BODY_BYTES = 2_097_152
    DEFAULT_MAX_LARGE_BODY_BYTES = 1_073_741_824
    CACHE_CONTROL_HEADER = "private, max-age=0, must-revalidate"

    BEACON_PATHS = Set.new(%w[/srv/pv /srv/se]).freeze
    UPLOAD_MEDIA_TYPES = Set.new(%w[multipart/form-data application/octet-stream]).freeze
    EMAIL_MEDIA_TYPES =
      Set.new(%w[application/json application/x-www-form-urlencoded multipart/form-data]).freeze
    WEBHOOK_MEDIA_TYPES =
      Set.new(
        %w[application/json application/x-www-form-urlencoded multipart/form-data text/plain],
      ).freeze
    JSON_MEDIA_TYPES = Set.new(%w[application/json]).freeze

    LargeBodyRoute = Data.define(:method, :path_pattern, :media_types, :max_bytes)

    DEFAULT_LARGE_BODY_ROUTES = [
      LargeBodyRoute.new(
        method: "POST",
        path_pattern: %r{\A/uploads(?:\.json)?\z},
        media_types: UPLOAD_MEDIA_TYPES,
        max_bytes: nil,
      ),
      LargeBodyRoute.new(
        method: "POST",
        path_pattern: %r{\A/admin/backups/upload(?:\.json)?\z},
        media_types: UPLOAD_MEDIA_TYPES,
        max_bytes: nil,
      ),
      LargeBodyRoute.new(
        method: "POST",
        path_pattern: %r{\A/admin/themes/(?:import|upload_asset)(?:\.json)?\z},
        media_types: UPLOAD_MEDIA_TYPES,
        max_bytes: nil,
      ),
      LargeBodyRoute.new(
        method: "POST",
        path_pattern: %r{\A/admin/badges/award/\d+(?:\.json)?\z},
        media_types: UPLOAD_MEDIA_TYPES,
        max_bytes: nil,
      ),
      LargeBodyRoute.new(
        method: "POST",
        path_pattern: %r{\A/admin/customize/watched_words/upload(?:\.json)?\z},
        media_types: UPLOAD_MEDIA_TYPES,
        max_bytes: nil,
      ),
      LargeBodyRoute.new(
        method: "POST",
        path_pattern: %r{\A/admin/config/emoji(?:/(?:import_preview|import_confirm))?(?:\.json)?\z},
        media_types: UPLOAD_MEDIA_TYPES,
        max_bytes: nil,
      ),
      LargeBodyRoute.new(
        method: "POST",
        path_pattern: %r{\A/invites/upload_csv(?:\.json)?\z},
        media_types: UPLOAD_MEDIA_TYPES,
        max_bytes: nil,
      ),
      LargeBodyRoute.new(
        method: "POST",
        path_pattern: %r{\A/tags/upload(?:\.json)?\z},
        media_types: UPLOAD_MEDIA_TYPES,
        max_bytes: nil,
      ),
      LargeBodyRoute.new(
        method: "POST",
        path_pattern: %r{\A/admin/plugins/blog/themes/import(?:\.json)?\z},
        media_types: UPLOAD_MEDIA_TYPES,
        max_bytes: nil,
      ),
      LargeBodyRoute.new(
        method: "POST",
        path_pattern:
          %r{\A/admin/plugins/discourse-ai/rag-document-fragments/files/upload(?:\.json)?\z},
        media_types: UPLOAD_MEDIA_TYPES,
        max_bytes: nil,
      ),
      LargeBodyRoute.new(
        method: "POST",
        path_pattern: %r{\A/discourse-post-event/events/\d+/csv-bulk-invite(?:\.json)?\z},
        media_types: UPLOAD_MEDIA_TYPES,
        max_bytes: nil,
      ),
      LargeBodyRoute.new(
        method: "POST",
        path_pattern: %r{\A/admin/email/handle_mail(?:\.json)?\z},
        media_types: EMAIL_MEDIA_TYPES,
        max_bytes: nil,
      ),
      LargeBodyRoute.new(
        method: "POST",
        path_pattern:
          %r{\A/webhooks/(?:aws|mailgun|mailjet|mailpace|mandrill|postmark|sendgrid|sparkpost)(?:\.json)?\z},
        media_types: WEBHOOK_MEDIA_TYPES,
        max_bytes: nil,
      ),
      LargeBodyRoute.new(
        method: "POST",
        path_pattern: %r{\A/admin/plugins/discourse-ai/ai-(?:agents|tools)/import(?:\.json)?\z},
        media_types: JSON_MEDIA_TYPES,
        max_bytes: nil,
      ),
    ].freeze

    def self.custom_large_body_routes
      @custom_large_body_routes ||= []
    end

    def self.register_large_body_route(method:, path_pattern:, media_types:, max_bytes: nil)
      custom_large_body_routes << LargeBodyRoute.new(
        method: method.to_s.upcase,
        path_pattern: path_pattern,
        media_types: Set.new(Array(media_types).map { |type| type.to_s.downcase }),
        max_bytes: max_bytes,
      )
    end

    def self.reset_custom_large_body_routes!
      @custom_large_body_routes = []
    end

    def initialize(app)
      @app = app
    end

    def call(env)
      method = env["REQUEST_METHOD"].to_s.upcase

      target_rejection = check_request_target(env, method)
      return target_rejection if target_rejection

      if method == "GET" || method == "HEAD"
        body_rejection = check_bodyless_method(env, method)
        return body_rejection if body_rejection
        return @app.call(env)
      end

      limit, reason, large_route = body_policy_for(env, method)
      return @app.call(env) if limit <= 0

      enforce_body_limit(env, method:, limit:, reason:, large_route:)
    end

    private

    def check_request_target(env, method)
      full_path = "#{env["SCRIPT_NAME"]}#{env["PATH_INFO"]}"
      if full_path.bytesize > MAX_PATH_BYTES
        return(
          reject(
            414,
            method:,
            reason: "path_too_long",
            observed: full_path.bytesize,
            limit: MAX_PATH_BYTES,
          )
        )
      end

      separators = full_path.count("/.")
      if separators > MAX_PATH_SEPARATORS
        return(
          reject(
            414,
            method:,
            reason: "path_too_many_separators",
            observed: separators,
            limit: MAX_PATH_SEPARATORS,
          )
        )
      end

      query_bytes = env["QUERY_STRING"].to_s.bytesize
      if query_bytes > MAX_QUERY_BYTES
        return(
          reject(
            414,
            method:,
            reason: "query_too_long",
            observed: query_bytes,
            limit: MAX_QUERY_BYTES,
          )
        )
      end

      nil
    end

    def check_bodyless_method(env, method)
      content_length = parse_content_length(env["CONTENT_LENGTH"])
      if content_length && content_length > 0
        return reject(413, method:, reason: "get_head_body", observed: content_length, limit: 0)
      end

      input = env["rack.input"]
      return nil unless input

      first_byte = input.read(1)
      if first_byte && !first_byte.empty?
        return reject(413, method:, reason: "get_head_body", observed: 1, limit: 0)
      end

      input.rewind if input.respond_to?(:rewind)
      nil
    end

    def body_policy_for(env, method)
      app_path = normalized_app_path(env)

      if method == "POST" && BEACON_PATHS.include?(app_path)
        return MAX_BEACON_BODY_BYTES, "beacon_body_too_large", false
      end

      route = match_large_body_route(method, app_path, extract_media_type(env))
      if route
        limit = route.max_bytes.nil? ? max_large_body_bytes : route.max_bytes
        return limit, "large_body_too_large", true
      end

      [max_body_bytes, "body_too_large", false]
    end

    def enforce_body_limit(env, method:, limit:, reason:, large_route:)
      content_length = parse_content_length(env["CONTENT_LENGTH"])
      if content_length && !chunked_transfer?(env)
        if content_length > limit
          return reject(413, method:, reason:, observed: content_length, limit:)
        end
        return @app.call(env)
      end

      input = env["rack.input"]
      return @app.call(env) unless input

      buffer, total_bytes, tempfile =
        read_bounded_stream(input, limit:, spill_threshold: large_route ? max_body_bytes : nil)
      if total_bytes > limit
        cleanup_tempfile(tempfile)
        return reject(413, method:, reason:, observed: total_bytes, limit:)
      end

      buffer.rewind
      env["rack.input"] = buffer
      env["CONTENT_LENGTH"] = total_bytes.to_s
      @app.call(env)
    ensure
      cleanup_tempfile(tempfile)
    end

    def read_bounded_stream(input, limit:, spill_threshold:)
      buffer = StringIO.new(+"")
      buffer.binmode
      tempfile = nil
      total_bytes = 0

      while (chunk = input.read(STREAM_READ_CHUNK_BYTES))
        break if chunk.empty?

        total_bytes += chunk.bytesize
        return buffer, total_bytes, tempfile if total_bytes > limit

        if spill_threshold && tempfile.nil? && total_bytes > spill_threshold
          tempfile = Tempfile.new("discourse-request-body")
          tempfile.binmode
          buffer.rewind
          IO.copy_stream(buffer, tempfile)
          buffer = tempfile
        end

        buffer.write(chunk)
      end

      [buffer, total_bytes, tempfile]
    end

    def cleanup_tempfile(tempfile)
      return unless tempfile

      tempfile.close!
    rescue IOError
      nil
    end

    def normalized_app_path(env)
      path = env["PATH_INFO"].to_s
      if env["SCRIPT_NAME"].to_s.empty? && Discourse.base_path.present? &&
           path.start_with?(Discourse.base_path)
        path = path.delete_prefix(Discourse.base_path)
      end
      path = path.chomp("/") if path.length > 1
      path
    end

    def extract_media_type(env)
      raw = env["CONTENT_TYPE"].to_s
      raw.split(";", 2).first.to_s.strip.downcase
    end

    def match_large_body_route(method, app_path, media_type)
      return nil if media_type.empty?

      all_routes = DEFAULT_LARGE_BODY_ROUTES + self.class.custom_large_body_routes
      all_routes.find do |route|
        route.method == method && route.media_types.include?(media_type) &&
          route.path_pattern.match?(app_path)
      end
    end

    def parse_content_length(raw)
      return nil if raw.nil?

      str = raw.to_s.strip
      return nil if str.empty? || !/\A\d+\z/.match?(str)

      str.to_i
    end

    def chunked_transfer?(env)
      env["HTTP_TRANSFER_ENCODING"].to_s.downcase.include?("chunked")
    end

    def max_body_bytes
      value = GlobalSetting.max_request_body_bytes.to_i
      value > 0 ? value : DEFAULT_MAX_BODY_BYTES
    end

    def max_large_body_bytes
      raw = GlobalSetting.max_large_request_body_bytes
      return DEFAULT_MAX_LARGE_BODY_BYTES if raw.nil?

      raw.to_i
    end

    def reject(status, method:, reason:, observed:, limit:)
      Rails.logger.warn(
        "Middleware::RequestLimits rejected request: reason=#{reason} method=#{method} observed=#{observed} limit=#{limit}",
      )
      body = method == "HEAD" ? [] : [status == 414 ? "URI Too Long" : "Payload Too Large"]
      [status, { "Content-Type" => "text/plain", "Cache-Control" => CACHE_CONTROL_HEADER }, body]
    end
  end
end
