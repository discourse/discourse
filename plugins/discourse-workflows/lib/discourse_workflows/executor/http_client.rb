# frozen_string_literal: true

module DiscourseWorkflows
  class Executor
    class HttpClient
      include Nodes::HttpHelpers
      include NodeErrorHandling

      Response = Struct.new(:status, :headers, :body, :status_message, keyword_init: true)

      REQUEST_TIMEOUT = 30
      DEFAULT_MAX_RETRIES = 0
      DEFAULT_RETRY_STATUSES = Set[429, 500, 502, 503, 504].freeze
      ERROR_BODY_MAX_BYTES = 10.kilobytes

      def initialize(exec_ctx, item_index = 0)
        @exec_ctx = exec_ctx
        @item_index = item_index
      end

      def request(method:, url:, headers: {}, body: nil, options: {})
        config = build_config(method, url, headers, body, options)
        request_method, uri, request_headers, request_body =
          DiscourseWorkflows::Nodes::HttpRequest::RequestBuilder.new(
            config,
            @exec_ctx,
            @item_index,
          ).build
        never_error = config.fetch("never_error", false)
        response, response_body =
          run_with_retries(request_method, uri, request_headers, request_body, config)
        if !never_error && !(200..299).cover?(response.code.to_i)
          filtered_url = filtered_url_for_logging(config["url"], config["query_params"])
          raise_node_error!(
            "HTTP #{config["method"]} #{filtered_url} failed with status #{response.code.to_i}",
            description: error_body_description(response_body),
          )
        end

        parsed =
          DiscourseWorkflows::Nodes::HttpRequest::ResponseParser.parse(
            response,
            body: response_body,
            max_size_kb: config["max_response_size_kb"],
            log: @exec_ctx.log,
          )
        Response.new(
          status: parsed[:status],
          headers: parsed[:headers],
          body: parsed[:body],
          status_message: parsed[:status_message],
        )
      end

      private

      def error_body_description(response_body)
        body = response_body.to_s.scrub("").strip
        return if body.empty?
        return body if body.bytesize <= ERROR_BODY_MAX_BYTES

        "#{body.byteslice(0, ERROR_BODY_MAX_BYTES).scrub("")}…"
      end

      def build_config(method, url, headers, body, options)
        config =
          options.to_h.stringify_keys.merge(
            "method" => method.to_s.upcase,
            "url" => url,
            "headers" => headers,
          )
        config["body"] = body unless body.nil?
        config
      end

      def run_with_retries(method, uri, headers, body, config)
        attempts = max_retries(config, method) + 1
        statuses = retry_statuses(config)
        max_bytes = Nodes::HttpRequest::ResponseParser.max_bytes(config["max_response_size_kb"])

        attempts.times do |attempt|
          request =
            Net::HTTPGenericRequest.new(
              method.to_s.upcase,
              !body.nil?,
              method != :head,
              uri.request_uri,
              headers,
            )
          response, data = read_response(uri, request, body, max_bytes)
          return response, data if statuses.exclude?(response.code.to_i) || attempt >= attempts - 1
        end
      end

      def read_response(uri, request, body, max_bytes)
        response = nil
        data = +"".b
        # One extra byte lets the parser distinguish truncation from an exact fit.
        FinalDestination::HTTP.start(
          uri.hostname,
          uri.port,
          use_ssl: uri.is_a?(URI::HTTPS),
          allow_custom_ports: true,
          read_timeout: REQUEST_TIMEOUT,
          total_timeout: REQUEST_TIMEOUT,
          max_body_bytes: max_bytes + 1,
        ) do |http|
          http.request(request, body) do |res|
            response = res
            res.read_body(data)
          end
        end
        [response, data]
      rescue FinalDestination::ResponseTooLarge
        raise if data.bytesize <= max_bytes

        [response, data]
      end

      def max_retries(config, method)
        config.fetch("max_retries") { default_max_retries(method) }.to_i.clamp(0, 5)
      end

      def default_max_retries(_method)
        DEFAULT_MAX_RETRIES
      end

      def retry_statuses(config)
        statuses = config["retry_statuses"]
        return DEFAULT_RETRY_STATUSES if statuses.blank?

        Set.new(Array(statuses).map(&:to_i))
      end
    end
  end
end
