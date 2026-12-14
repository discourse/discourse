# frozen_string_literal: true

require "cgi"
require "json"
require "openssl"
require "uri"

module DiscourseSubscriptions
  module Stripe
    API_BASE = "https://api.stripe.com"
    API_VERSION = "2024-04-10"
    USER_AGENT =
      "Discourse Subscriptions/2.8.2 (https://github.com/discourse/discourse-subscriptions)"
    DEFAULT_OPEN_TIMEOUT = 30
    DEFAULT_READ_TIMEOUT = 80
    DEFAULT_WEBHOOK_TOLERANCE = 300

    class << self
      attr_accessor :api_key
    end

    class StripeError < StandardError
      attr_reader :http_status, :http_body, :json_body, :code

      def initialize(message = nil, http_status: nil, http_body: nil, json_body: nil, code: nil)
        @http_status = http_status
        @http_body = http_body
        @json_body = json_body
        @code = code
        super(message)
      end
    end

    class InvalidRequestError < StripeError
    end

    class CardError < StripeError
    end

    class APIConnectionError < StripeError
    end

    class SignatureVerificationError < StripeError
    end

    class StripeObject < ActiveSupport::HashWithIndifferentAccess
      def self.wrap(value)
        case value
        when Hash
          obj = new
          value.each { |k, v| obj[k] = wrap(v) }
          obj
        when Array
          value.map { |v| wrap(v) }
        else
          value
        end
      end

      def to_h
        deep_symbolize_keys.to_h
      end

      def method_missing(name, *args, &block)
        key = name.to_s
        return self[key] if args.empty? && key?(key)
        super
      end

      def respond_to_missing?(name, include_private = false)
        key?(name.to_s) || super
      end
    end

    module Client
      def self.request(method, path, params: {}, opts: {})
        api_key =
          opts[:api_key] || opts["api_key"] || DiscourseSubscriptions::Stripe.api_key ||
            SiteSetting.discourse_subscriptions_secret_key
        encoded = encode_params(params)

        url =
          if method == :get && !encoded.empty?
            "#{API_BASE}#{path}?#{encoded}"
          else
            "#{API_BASE}#{path}"
          end

        uri = URI.parse(url)
        headers = {
          "Authorization" => "Bearer #{api_key}",
          "Stripe-Version" => API_VERSION,
          "User-Agent" => USER_AGENT,
        }

        req =
          case method
          when :get
            Net::HTTP::Get.new(uri.request_uri, headers)
          when :post
            headers["Content-Type"] = "application/x-www-form-urlencoded"
            r = Net::HTTP::Post.new(uri.request_uri, headers)
            r.body = encoded
            r
          when :delete
            headers["Content-Type"] = "application/x-www-form-urlencoded" if !encoded.empty?
            r = Net::HTTP::Delete.new(uri.request_uri, headers)
            r.body = encoded if !encoded.empty?
            r
          else
            raise ArgumentError, "Unsupported HTTP method: #{method}"
          end

        response =
          begin
            FinalDestination::HTTP.start(
              uri.host,
              uri.port,
              use_ssl: true,
              open_timeout: DEFAULT_OPEN_TIMEOUT,
              read_timeout: DEFAULT_READ_TIMEOUT,
            ) { |http| http.request(req) }
          rescue StandardError => e
            raise APIConnectionError.new(e.message)
          end

        handle_response(response)
      end

      def self.encode_params(params, prefix = nil)
        pairs = []
        flatten_params(params, prefix, pairs)
        pairs
          .map { |k, v| "#{URI.encode_www_form_component(k)}=#{URI.encode_www_form_component(v)}" }
          .join("&")
      end

      def self.flatten_params(value, prefix, pairs)
        case value
        when Hash
          value.each do |k, v|
            next if v.nil?
            key = prefix ? "#{prefix}[#{k}]" : k.to_s
            flatten_params(v, key, pairs)
          end
        when Array
          value.each_with_index do |v, idx|
            next if v.nil?
            flatten_params(v, "#{prefix}[#{idx}]", pairs)
          end
        else
          pairs << [prefix, value.to_s] if prefix
        end
      end

      def self.handle_response(response)
        status = response.code.to_i
        body = response.body.to_s
        parsed = body.empty? ? {} : JSON.parse(body)

        return StripeObject.wrap(parsed) if status >= 200 && status < 300

        error_data = parsed.is_a?(Hash) ? parsed["error"] : nil
        message =
          (error_data.is_a?(Hash) && error_data["message"]) || "Stripe API error (HTTP #{status})"
        code = error_data.is_a?(Hash) ? error_data["code"] : nil
        type = error_data.is_a?(Hash) ? error_data["type"] : nil

        error_class =
          if type == "card_error" || status == 402
            CardError
          elsif type == "invalid_request_error" || status == 400 || status == 404
            InvalidRequestError
          else
            StripeError
          end

        raise error_class.new(
                message,
                http_status: status,
                http_body: body,
                json_body: parsed,
                code: code,
              )
      rescue JSON::ParserError
        raise StripeError.new(
                "Invalid response from Stripe API (HTTP #{status})",
                http_status: status,
                http_body: body,
              )
      end
    end

    module ResourceHelpers
      def construct_from(values)
        StripeObject.wrap(values)
      end

      def escape_id(id)
        CGI.escape(id.to_s)
      end

      def extract_retrieve_args(id_or_params, opts)
        if id_or_params.is_a?(Hash)
          params = id_or_params.dup
          id = params.delete(:id) || params.delete("id")
          [id, params, opts]
        else
          [id_or_params, {}, opts]
        end
      end
    end

    module Charge
      def self.list(params = {}, opts = {})
        Client.request(:get, "/v1/charges", params: params, opts: opts)
      end
    end

    module Checkout
      module Session
        extend ResourceHelpers

        def self.list_line_items(id, params = {}, opts = {})
          Client.request(
            :get,
            "/v1/checkout/sessions/#{escape_id(id)}/line_items",
            params: params,
            opts: opts,
          )
        end
      end
    end

    module Coupon
      extend ResourceHelpers

      def self.create(params = {}, opts = {})
        Client.request(:post, "/v1/coupons", params: params, opts: opts)
      end

      def self.delete(id, params = {}, opts = {})
        Client.request(:delete, "/v1/coupons/#{escape_id(id)}", params: params, opts: opts)
      end
    end

    module Customer
      extend ResourceHelpers

      def self.create(params = {}, opts = {})
        Client.request(:post, "/v1/customers", params: params, opts: opts)
      end

      def self.list(params = {}, opts = {})
        Client.request(:get, "/v1/customers", params: params, opts: opts)
      end

      def self.retrieve(id, opts = {})
        id, params, opts = extract_retrieve_args(id, opts)
        Client.request(:get, "/v1/customers/#{escape_id(id)}", params: params, opts: opts)
      end

      def self.update(id, params = {}, opts = {})
        Client.request(:post, "/v1/customers/#{escape_id(id)}", params: params, opts: opts)
      end
    end

    module Invoice
      extend ResourceHelpers

      def self.create(params = {}, opts = {})
        Client.request(:post, "/v1/invoices", params: params, opts: opts)
      end

      def self.finalize_invoice(id, params = {}, opts = {})
        Client.request(:post, "/v1/invoices/#{escape_id(id)}/finalize", params: params, opts: opts)
      end

      def self.list(params = {}, opts = {})
        Client.request(:get, "/v1/invoices", params: params, opts: opts)
      end

      def self.pay(id, params = {}, opts = {})
        Client.request(:post, "/v1/invoices/#{escape_id(id)}/pay", params: params, opts: opts)
      end

      def self.retrieve(id, opts = {})
        id, params, opts = extract_retrieve_args(id, opts)
        Client.request(:get, "/v1/invoices/#{escape_id(id)}", params: params, opts: opts)
      end
    end

    module InvoiceItem
      def self.create(params = {}, opts = {})
        Client.request(:post, "/v1/invoiceitems", params: params, opts: opts)
      end
    end

    module PaymentIntent
      extend ResourceHelpers

      def self.list(params = {}, opts = {})
        Client.request(:get, "/v1/payment_intents", params: params, opts: opts)
      end

      def self.retrieve(id, opts = {})
        id, params, opts = extract_retrieve_args(id, opts)
        Client.request(:get, "/v1/payment_intents/#{escape_id(id)}", params: params, opts: opts)
      end
    end

    module PaymentMethod
      extend ResourceHelpers

      def self.attach(id, params = {}, opts = {})
        Client.request(
          :post,
          "/v1/payment_methods/#{escape_id(id)}/attach",
          params: params,
          opts: opts,
        )
      end
    end

    module Price
      extend ResourceHelpers

      def self.create(params = {}, opts = {})
        Client.request(:post, "/v1/prices", params: params, opts: opts)
      end

      def self.list(params = {}, opts = {})
        Client.request(:get, "/v1/prices", params: params, opts: opts)
      end

      def self.retrieve(id, opts = {})
        id, params, opts = extract_retrieve_args(id, opts)
        Client.request(:get, "/v1/prices/#{escape_id(id)}", params: params, opts: opts)
      end

      def self.update(id, params = {}, opts = {})
        Client.request(:post, "/v1/prices/#{escape_id(id)}", params: params, opts: opts)
      end
    end

    module Product
      extend ResourceHelpers

      def self.create(params = {}, opts = {})
        Client.request(:post, "/v1/products", params: params, opts: opts)
      end

      def self.delete(id, params = {}, opts = {})
        Client.request(:delete, "/v1/products/#{escape_id(id)}", params: params, opts: opts)
      end

      def self.list(params = {}, opts = {})
        Client.request(:get, "/v1/products", params: params, opts: opts)
      end

      def self.retrieve(id, opts = {})
        id, params, opts = extract_retrieve_args(id, opts)
        Client.request(:get, "/v1/products/#{escape_id(id)}", params: params, opts: opts)
      end

      def self.update(id, params = {}, opts = {})
        Client.request(:post, "/v1/products/#{escape_id(id)}", params: params, opts: opts)
      end
    end

    module PromotionCode
      extend ResourceHelpers

      def self.create(params = {}, opts = {})
        Client.request(:post, "/v1/promotion_codes", params: params, opts: opts)
      end

      def self.list(params = {}, opts = {})
        Client.request(:get, "/v1/promotion_codes", params: params, opts: opts)
      end

      def self.update(id, params = {}, opts = {})
        Client.request(:post, "/v1/promotion_codes/#{escape_id(id)}", params: params, opts: opts)
      end
    end

    module Refund
      def self.create(params = {}, opts = {})
        Client.request(:post, "/v1/refunds", params: params, opts: opts)
      end
    end

    module Subscription
      extend ResourceHelpers

      def self.cancel(id, params = {}, opts = {})
        Client.request(:delete, "/v1/subscriptions/#{escape_id(id)}", params: params, opts: opts)
      end

      def self.create(params = {}, opts = {})
        Client.request(:post, "/v1/subscriptions", params: params, opts: opts)
      end

      def self.list(params = {}, opts = {})
        Client.request(:get, "/v1/subscriptions", params: params, opts: opts)
      end

      def self.retrieve(id, opts = {})
        id, params, opts = extract_retrieve_args(id, opts)
        Client.request(:get, "/v1/subscriptions/#{escape_id(id)}", params: params, opts: opts)
      end

      def self.update(id, params = {}, opts = {})
        Client.request(:post, "/v1/subscriptions/#{escape_id(id)}", params: params, opts: opts)
      end
    end

    module Webhook
      def self.construct_event(payload, sig_header, secret, tolerance: DEFAULT_WEBHOOK_TOLERANCE)
        verify_header(payload, sig_header, secret, tolerance: tolerance)
        StripeObject.wrap(JSON.parse(payload))
      end

      def self.verify_header(payload, sig_header, secret, tolerance: DEFAULT_WEBHOOK_TOLERANCE)
        raise SignatureVerificationError, "Missing Stripe-Signature header" if sig_header.blank?

        timestamp = nil
        signatures = []

        sig_header
          .split(",")
          .each do |part|
            k, v = part.strip.split("=", 2)
            next if k.nil? || v.nil?

            if k == "t"
              timestamp = Integer(v, 10, exception: false)
            elsif k == "v1"
              signatures << v
            end
          end

        if timestamp.nil? || signatures.empty?
          raise SignatureVerificationError, "Unable to extract timestamp and signatures from header"
        end

        expected = OpenSSL::HMAC.hexdigest("SHA256", secret, "#{timestamp}.#{payload}")
        matched =
          signatures.any? do |sig|
            sig.bytesize == expected.bytesize &&
              ActiveSupport::SecurityUtils.secure_compare(sig, expected)
          end

        if !matched
          raise SignatureVerificationError,
                "No signatures found matching the expected signature for payload"
        end

        if tolerance && (Time.now.to_i - timestamp).abs > tolerance
          raise SignatureVerificationError, "Timestamp outside the tolerance zone"
        end

        true
      end
    end
  end
end
