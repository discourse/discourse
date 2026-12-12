# frozen_string_literal: true

RSpec.describe VideoPlatform::HmacSigner do
  describe ".issue_rs256_jwt" do
    subject(:jwt) { described_class.issue_rs256_jwt(payload: { sub: "video_1" }, private_key_pem:) }

    let(:key) { OpenSSL::PKey::RSA.new(2048) }
    let(:private_key_pem) { key.to_pem }

    def signed_by_key?(jwt)
      signing_input, _, signature = jwt.rpartition(".")
      key.public_key.verify(
        OpenSSL::Digest.new("SHA256"),
        Base64.urlsafe_decode64(signature),
        signing_input,
      )
    end

    it "signs with the key" do
      expect(signed_by_key?(jwt)).to eq(true)
      expect(JSON.parse(Base64.urlsafe_decode64(jwt.split(".")[1]))).to eq("sub" => "video_1")
    end

    context "when the key lost its line breaks in a field of one line" do
      let(:private_key_pem) { key.to_pem.gsub("\n", " ") }

      it "signs with the key" do
        expect(signed_by_key?(jwt)).to eq(true)
      end
    end

    context "when the key lost its line breaks and the spaces between them" do
      let(:private_key_pem) { key.to_pem.delete("\n") }

      it "signs with the key" do
        expect(signed_by_key?(jwt)).to eq(true)
      end
    end
  end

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
        described_class.issue_token(payload: { scope: "playback" }, secret: "s", expires_in: 60)

      expect(described_class.verify_token(token, secret: "s")).to include("scope" => "playback")
      expect(described_class.verify_token(token, secret: "other")).to be_nil

      freeze_time(61.seconds.from_now)
      expect(described_class.verify_token(token, secret: "s")).to be_nil
    end
  end
end
