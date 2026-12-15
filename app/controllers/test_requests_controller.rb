# frozen_string_literal: true

# This controller's actions are only available in the test environment to help with more complex testing requirements
class TestRequestsController < ApplicationController
  if Rails.env.test?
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
  end
end
