# frozen_string_literal: true

RSpec.describe VideoPlatform::HmacSigner do
  describe ".verify_request?" do
    let(:timestamp) { Time.now.to_i }
    let(:signature) { described_class.sign_request(secret: "s3cret", timestamp:, payload: "body") }

    def verified?(**changes)
      described_class.verify_request?(
        secret: "s3cret",
        timestamp:,
        payload: "body",
        signature:,
        **changes,
      )
    end

    it "takes a request signed with the secret a moment ago" do
      expect(verified?).to eq(true)
    end

    it "refuses another payload, another secret and a signature of some time ago" do
      expect(verified?(payload: "other body")).to eq(false)
      expect(verified?(secret: "other")).to eq(false)

      freeze_time((described_class::DEFAULT_TOLERANCE_SECONDS + 1).seconds.from_now)
      expect(verified?).to eq(false)
    end
  end

  describe ".verify_token" do
    it "gives back the payload of a token until it expires" do
      token =
        described_class.issue_token(
          payload: {
            scope: "transcoder_callback",
          },
          secret: "s",
          expires_in: 60,
        )

      expect(described_class.verify_token(token, secret: "s")).to include(
        "scope" => "transcoder_callback",
      )
      expect(described_class.verify_token(token, secret: "other")).to be_nil

      freeze_time(61.seconds.from_now)
      expect(described_class.verify_token(token, secret: "s")).to be_nil
    end
  end
end
