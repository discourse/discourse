# frozen_string_literal: true

module DiscourseWorkflows
  module Nodes
    module HttpRequest
      class ResponseParser
        MAX_RESPONSE_BODY_SIZE = 1.megabyte
        MAX_ALLOWED_SIZE = 10.megabytes

        def self.max_bytes(max_size_kb)
          return MAX_RESPONSE_BODY_SIZE unless max_size_kb

          max_size_kb.to_i.kilobytes.clamp(1.kilobyte, MAX_ALLOWED_SIZE)
        end

        def self.parse(response, max_size_kb: nil, log: nil, body: response.body)
          {
            status: response.code.to_i,
            status_message: response.message,
            headers: response.each_header.to_h,
            body: parse_body(response, body, max_bytes(max_size_kb), log),
          }
        end

        def self.parse_body(response, body, max_size, log)
          content_type = response["content-type"] || ""
          body = truncate_body(body, max_size, log)

          if content_type.include?("application/json")
            JSON.parse(body)
          else
            { "data" => body }
          end
        rescue JSON::ParserError
          { "data" => body }
        end

        def self.truncate_body(raw_body, max_size, log)
          if raw_body.is_a?(String) && raw_body.bytesize > max_size
            log&.warn("Response body truncated to #{max_size} bytes")
            raw_body.scrub("").byteslice(0, max_size).scrub("")
          else
            raw_body.to_s
          end
        end

        private_class_method :parse_body, :truncate_body
      end
    end
  end
end
