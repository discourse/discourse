# frozen_string_literal: true

module Discourse
  class GithubApi
    API_ROOT = "https://api.github.com"
    ALLOWED_HOSTS = %w[api.github.com raw.githubusercontent.com].freeze
    DEFAULT_ACCEPT = "application/vnd.github+json"
    ETAG_MAX_BYTES = 512.kilobytes
    MAX_REDIRECTS = 3
    REDIRECT_STATUSES = [301, 302, 307, 308].freeze

    class Error < StandardError
      attr_reader :status

      def initialize(message = nil, status: nil)
        @status = status
        super(message || "GitHub API error (status #{status})")
      end
    end

    class NotFound < Error
    end

    class Unauthorized < Error
    end

    class RateLimited < Error
    end

    def self.for(token:)
      (@clients ||= {})[token.to_s] ||= new(token)
    end

    def self.reset_clients!
      @clients = {}
    end

    def initialize(token)
      @token = token.presence
    end

    def backing_off?
      GithubRateLimit.backing_off?(@token)
    end

    def get(path, accept: DEFAULT_ACCEPT, **params)
      parse(request(:get, path, params:, accept:))
    end

    def post(path, body = nil, accept: DEFAULT_ACCEPT)
      parse(request(:post, path, body:, accept:))
    end

    def raw_get(path, accept: DEFAULT_ACCEPT)
      request(:get, path, accept:, cache_etag: false)
    end

    private

    def parse(body)
      body.present? ? ::MultiJson.load(body) : nil
    end

    def request(method, path, params: {}, body: nil, accept:, cache_etag: true)
      raise RateLimited, "GitHub rate limit backoff active" if backing_off?

      url = path.start_with?("http") ? path : "#{API_ROOT}#{path}"
      etag_key = (etag_cache_key(url, params, accept) if cache_etag && method == :get)
      cached = (Discourse.cache.read(etag_key) if etag_key)

      response, backed_off =
        perform_following_redirects(method, url, params:, body:, accept:, etag: cached&.dig(:etag))

      case response.code.to_i
      when 200..299
        store_etag(etag_key, response) if etag_key
        response.body
      when 304
        cached&.dig(:body)
      when 401
        raise Unauthorized.new(status: 401)
      when 404
        raise NotFound.new(status: 404)
      else
        raise RateLimited.new("GitHub rate limited", status: response.code.to_i) if backed_off
        raise Error.new(status: response.code.to_i)
      end
    end

    def perform_following_redirects(method, url, **)
      (MAX_REDIRECTS + 1).times do
        ensure_allowed_url!(url)
        response = perform(method, url, **)
        backed_off = GithubRateLimit.note_response_headers(response.each_header.to_h, token: @token)
        location = response["location"]
        if backed_off || REDIRECT_STATUSES.exclude?(response.code.to_i) || location.blank?
          return response, backed_off
        end
        url = URI.join(url, location).to_s
      end

      raise Error, "GitHub API redirect limit exceeded"
    rescue URI::Error => e
      raise Error, "Invalid GitHub API URL: #{e.message}"
    end

    def ensure_allowed_url!(url)
      uri = URI.parse(url)
      return if uri.scheme == "https" && ALLOWED_HOSTS.include?(uri.host&.downcase)
      raise Error, "Refusing to call non-GitHub host: #{uri.host.inspect}"
    end

    def perform(method, url, params:, body:, accept:, etag:)
      headers = { "Accept" => accept, "User-Agent" => Discourse.user_agent }
      headers["Authorization"] = "Bearer #{@token}" if @token
      headers["If-None-Match"] = etag if etag.present?
      headers["Content-Type"] = "application/json" if body

      uri = URI(url)
      uri.query = [uri.query.presence, URI.encode_www_form(params)].compact.join(
        "&",
      ) if params.present?
      FinalDestination::HTTP.start(uri.hostname, uri.port, use_ssl: uri.is_a?(URI::HTTPS)) do |http|
        http.send_request(
          method.to_s.upcase,
          uri.request_uri,
          body && ::MultiJson.dump(body),
          headers,
        )
      end
    rescue *FinalDestination::REQUEST_ERRORS => e
      raise Error.new("GitHub API request failed: #{e.class}"), cause: nil
    end

    def etag_cache_key(url, params, accept)
      identity = @token ? Digest::SHA1.hexdigest(@token) : "anon"
      query = params.present? ? "?#{params.to_query}" : ""
      "github_etag:#{identity}:#{accept}:#{url}#{query}"
    end

    def store_etag(key, response)
      etag = response["etag"]
      return if etag.blank? || response.body.to_s.bytesize > ETAG_MAX_BYTES

      Discourse.cache.write(key, { etag:, body: response.body }, expires_in: 1.day)
    end
  end
end
