# frozen_string_literal: true

# This controller's actions are only available in the test environment to help with more complex testing requirements
class TestRequestsController < ApplicationController
  if Rails.env.test?
    skip_before_action :check_xhr,
                       only: %i[
                         test_csp_svg
                         test_csp_svg_with_policy
                         test_csp_file
                         test_csp_text
                         test_csp_hijacked_svg
                         test_csp_hijacked_file
                       ]

    def test_net_http_timeouts
      net_http = FinalDestination::HTTP.new("example.com")

      render json: {
               open_timeout: net_http.open_timeout,
               read_timeout: net_http.read_timeout,
               write_timeout: net_http.write_timeout,
               max_retries: net_http.max_retries,
               total_timeout: net_http.total_timeout,
               max_body_bytes: net_http.max_body_bytes,
             }
    end

    def test_net_http_headers
      net_http_get = FinalDestination::HTTP::Get.new("example.com")

      render json: net_http_get
    end

    def test_postgres_readonly
      raise PG::ReadOnlySqlTransaction, "cannot execute INSERT in a read-only transaction"
    end

    def test_csp_svg
      render body: "<svg/>", content_type: "image/svg+xml"
    end

    def test_csp_svg_with_policy
      response.headers["Content-Security-Policy"] = "sandbox; img-src 'self'"
      render body: "<svg/>", content_type: "image/svg+xml"
    end

    def test_csp_file
      send_file Rails.root.join("spec/fixtures/images/logo.png"), disposition: nil
    end

    def test_csp_text
      render plain: "hello"
    end

    def test_csp_hijacked_svg
      hijack { render body: "<svg/>", content_type: "image/svg+xml" }
    end

    def test_csp_hijacked_file
      hijack { send_file Rails.root.join("spec/fixtures/images/logo.png"), disposition: nil }
    end
  end
end
