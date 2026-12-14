# frozen_string_literal: true

RSpec.describe DiscourseSubscriptions::Stripe do
  let(:opts) { { api_key: "sk_test_123" } }

  describe DiscourseSubscriptions::Stripe::Client do
    it "sends GET requests with encoded nested query parameters and Stripe headers" do
      stub =
        stub_request(
          :get,
          "https://api.stripe.com/v1/products?ids%5B0%5D=prod_1&ids%5B1%5D=prod_2&active=true&limit=100",
        ).with(
          headers: {
            "Authorization" => "Bearer sk_test_123",
            "Stripe-Version" => DiscourseSubscriptions::Stripe::API_VERSION,
            "User-Agent" => DiscourseSubscriptions::Stripe::USER_AGENT,
          },
        ).to_return(
          status: 200,
          body: { data: [{ id: "prod_1", name: "Gold" }], has_more: false }.to_json,
          headers: {
            "Content-Type" => "application/json",
          },
        )

      result =
        DiscourseSubscriptions::Stripe::Product.list(
          { ids: %w[prod_1 prod_2], active: true, limit: 100, unused: nil },
          opts,
        )

      expect(stub).to have_been_requested
      expect(result[:data].first[:id]).to eq("prod_1")
      expect(result.data.first.name).to eq("Gold")
      expect(result[:has_more]).to eq(false)
    end

    it "sends POST requests with form-encoded nested hashes and arrays" do
      stub =
        stub_request(:post, "https://api.stripe.com/v1/subscriptions").with(
          headers: {
            "Authorization" => "Bearer sk_test_123",
            "Content-Type" => "application/x-www-form-urlencoded",
          },
          body:
            "customer=cus_1&items%5B0%5D%5Bprice%5D=price_1&metadata%5Buser_id%5D=42&automatic_tax%5Benabled%5D=true",
        ).to_return(
          status: 200,
          body: { id: "sub_1", status: "active" }.to_json,
          headers: {
            "Content-Type" => "application/json",
          },
        )

      result =
        DiscourseSubscriptions::Stripe::Subscription.create(
          {
            customer: "cus_1",
            items: [{ price: "price_1" }],
            metadata: {
              user_id: 42,
            },
            trial_period_days: nil,
            automatic_tax: {
              enabled: true,
            },
          },
          opts,
        )

      expect(stub).to have_been_requested
      expect(result[:id]).to eq("sub_1")
      expect(result.status).to eq("active")
    end

    it "sends DELETE requests and escapes resource IDs in paths" do
      stub =
        stub_request(:delete, "https://api.stripe.com/v1/products/prod_a%2Fb").to_return(
          status: 200,
          body: { id: "prod_a/b", deleted: true }.to_json,
          headers: {
            "Content-Type" => "application/json",
          },
        )

      result = DiscourseSubscriptions::Stripe::Product.delete("prod_a/b", {}, opts)

      expect(stub).to have_been_requested
      expect(result[:deleted]).to eq(true)
    end

    it "supports retrieve with either a string ID or a hash with expand" do
      stub =
        stub_request(
          :get,
          "https://api.stripe.com/v1/invoices/in_1?expand%5B0%5D=payment_intent",
        ).to_return(
          status: 200,
          body: { id: "in_1", payment_intent: { id: "pi_1" } }.to_json,
          headers: {
            "Content-Type" => "application/json",
          },
        )

      result =
        DiscourseSubscriptions::Stripe::Invoice.retrieve(
          { id: "in_1", expand: ["payment_intent"] },
          opts,
        )

      expect(stub).to have_been_requested
      expect(result[:payment_intent][:id]).to eq("pi_1")
    end

    it "maps Stripe API error responses to matching error classes" do
      stub_request(:get, "https://api.stripe.com/v1/products/missing").to_return(
        status: 404,
        body: { error: { type: "invalid_request_error", message: "No such product" } }.to_json,
      )

      expect { DiscourseSubscriptions::Stripe::Product.retrieve("missing", opts) }.to raise_error(
        DiscourseSubscriptions::Stripe::InvalidRequestError,
        "No such product",
      )

      stub_request(:post, "https://api.stripe.com/v1/refunds").to_return(
        status: 402,
        body: { error: { type: "card_error", message: "Your card was declined." } }.to_json,
      )

      expect { DiscourseSubscriptions::Stripe::Refund.create({}, opts) }.to raise_error(
        DiscourseSubscriptions::Stripe::CardError,
        "Your card was declined.",
      )
    end

    it "wraps network errors in APIConnectionError" do
      stub_request(:get, "https://api.stripe.com/v1/charges").to_timeout

      expect { DiscourseSubscriptions::Stripe::Charge.list({}, opts) }.to raise_error(
        DiscourseSubscriptions::Stripe::APIConnectionError,
      )
    end
  end

  describe DiscourseSubscriptions::Stripe::Webhook do
    let(:secret) { "whsec_test_secret" }
    let(:payload) do
      { id: "evt_1", type: "checkout.session.completed", data: { object: { id: "cs_1" } } }.to_json
    end

    def sign(body, timestamp: Time.now.to_i, key: secret)
      sig = OpenSSL::HMAC.hexdigest("SHA256", key, "#{timestamp}.#{body}")
      "t=#{timestamp},v1=#{sig}"
    end

    it "verifies a valid signature and returns a StripeObject" do
      event = described_class.construct_event(payload, sign(payload), secret)

      expect(event[:id]).to eq("evt_1")
      expect(event[:type]).to eq("checkout.session.completed")
      expect(event[:data][:object][:id]).to eq("cs_1")
    end

    it "accepts multiple v1 signatures during secret rotation" do
      timestamp = Time.now.to_i
      valid_sig = OpenSSL::HMAC.hexdigest("SHA256", secret, "#{timestamp}.#{payload}")
      header = "t=#{timestamp},v1=deadbeef,v1=#{valid_sig}"

      event = described_class.construct_event(payload, header, secret)
      expect(event[:id]).to eq("evt_1")
    end

    it "rejects invalid signatures, missing headers, and expired timestamps" do
      expect { described_class.construct_event(payload, nil, secret) }.to raise_error(
        DiscourseSubscriptions::Stripe::SignatureVerificationError,
      )

      expect {
        described_class.construct_event(payload, sign(payload, key: "wrong_secret"), secret)
      }.to raise_error(DiscourseSubscriptions::Stripe::SignatureVerificationError)

      expect {
        described_class.construct_event(
          payload,
          sign(payload, timestamp: Time.now.to_i - 600),
          secret,
        )
      }.to raise_error(DiscourseSubscriptions::Stripe::SignatureVerificationError)
    end
  end
end
