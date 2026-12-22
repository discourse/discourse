# frozen_string_literal: true

module DiscourseAi
  module Agents
    class ToolRunner
      module HTTP
        def attach_http(host_functions)
          %i[get post put patch delete].each do |method|
            host_functions.attach(
              "_http_#{method}",
              ->(url, options) do
                @http_requests_made += 1
                if @http_requests_made > MAX_HTTP_REQUESTS
                  raise TooManyRequestsError.new("Tool made too many HTTP requests")
                end

                in_attached_function { tool_http_request(url, method, options || {}) }
              end,
            )
          end
        end

        private

        # Messages reach the script, so they must not name hosts, addresses or Ruby internals.
        def tool_http_request(url, method, options)
          request_options = { headers: options["headers"] || {} }
          request_options[:method] = method if method != :get
          request_options[:body] = options["body"] if method != :get

          result = nil
          DiscourseAi::Agents::Tools::Tool.send_http_request(url, **request_options) do |response|
            body =
              if options["base64Encode"]
                Base64.strict_encode64(response.body)
              else
                utf8_body(response.body)
              end
            result = { body: body, status: response.code.to_i }
          end

          result || raise(QuickRacer::ScriptError, "HTTP request failed: URL is invalid or blocked")
        rescue FinalDestination::SSRFDetector::LookupFailedError
          raise QuickRacer::ScriptError, "HTTP request failed: could not resolve host"
        rescue FinalDestination::SSRFError, FinalDestination::UrlEncodingError, URI::Error
          raise QuickRacer::ScriptError, "HTTP request failed: URL is invalid or blocked"
        rescue Timeout::Error
          raise QuickRacer::ScriptError, "HTTP request failed: timed out"
        rescue OpenSSL::SSL::SSLError
          raise QuickRacer::ScriptError, "HTTP request failed: TLS error"
        rescue SocketError, SystemCallError, IOError
          raise QuickRacer::ScriptError, "HTTP request failed: could not connect"
        rescue Net::HTTPBadResponse, Net::ProtocolError, Net::HTTPHeaderSyntaxError, Zlib::Error
          raise QuickRacer::ScriptError, "HTTP request failed: invalid response"
        end

        def utf8_body(body)
          body && String.new(body, encoding: Encoding::UTF_8).scrub
        end
      end
    end
  end
end
