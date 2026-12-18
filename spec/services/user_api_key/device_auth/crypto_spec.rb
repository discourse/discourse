# frozen_string_literal: true

RSpec.describe UserApiKey::DeviceAuth::Crypto do
  let(:key) { OpenSSL::PKey::RSA.new(2048) }
  let(:public_key_pem) { key.public_key.to_pem }

  describe ".parse_public_key!" do
    it "parses RSA public keys" do
      expect(described_class.parse_public_key!(public_key_pem)).to be_a(OpenSSL::PKey::RSA)
    end

    it "raises an invalid parameter error for invalid keys" do
      expect { described_class.parse_public_key!("not a key") }.to raise_error(
        Discourse::InvalidParameters,
      )
    end

    it "rejects non-string public keys without generating a keypair" do
      expect { described_class.parse_public_key!(4096) }.to raise_error(
        Discourse::InvalidParameters,
      )
    end

    it "parses PKCS#1 and CRLF formatted RSA public keys" do
      pkcs1_pem =
        "-----BEGIN RSA PUBLIC KEY-----\r\n" \
          "#{[OpenSSL::ASN1::Sequence.new([OpenSSL::ASN1::Integer.new(key.public_key.n), OpenSSL::ASN1::Integer.new(key.public_key.e)]).to_der].pack("m0").scan(/.{1,64}/).join("\r\n")}\r\n" \
          "-----END RSA PUBLIC KEY-----\r\n"

      expect(described_class.parse_public_key!(pkcs1_pem)).to be_a(OpenSSL::PKey::RSA)
      expect(described_class.parse_public_key!(public_key_pem.gsub("\n", "\r\n"))).to be_a(
        OpenSSL::PKey::RSA,
      )
      expect(described_class.parse_public_key!("\n#{public_key_pem}")).to be_a(OpenSSL::PKey::RSA)
    end

    it "rejects oversized keys" do
      oversized =
        public_key_pem + ("\n" * (UserApiKey::DeviceAuth::MAX_DEVICE_PUBLIC_KEY_LENGTH + 1))

      expect { described_class.parse_public_key!(oversized) }.to raise_error(
        Discourse::InvalidParameters,
      )
    end

    it "rejects keys with invalid or non-ASCII-compatible encodings" do
      invalid_utf8 = public_key_pem.dup.concat("\xFF".b)
      utf16 = public_key_pem.encode("UTF-16LE")

      expect { described_class.parse_public_key!(invalid_utf8) }.to raise_error(
        Discourse::InvalidParameters,
      )
      expect { described_class.parse_public_key!(utf16) }.to raise_error(
        Discourse::InvalidParameters,
      )
    end

    it "rejects non-public, non-RSA, multi-block, and oversized-modulus keys" do
      ec_public_pem = OpenSSL::PKey::EC.generate("prime256v1").public_to_pem
      dsa_parameters =
        OpenSSL::ASN1::Sequence.new(
          [
            OpenSSL::ASN1::Integer.new((2**15_000) - 159),
            OpenSSL::ASN1::Integer.new(3),
            OpenSSL::ASN1::Integer.new(2),
          ],
        )
      dsa_algorithm =
        OpenSSL::ASN1::Sequence.new(
          [OpenSSL::ASN1::ObjectId.new("1.2.840.10040.4.1"), dsa_parameters],
        )
      crafted_dsa_der =
        OpenSSL::ASN1::Sequence.new(
          [
            OpenSSL::ASN1::Integer.new(0),
            dsa_algorithm,
            OpenSSL::ASN1::OctetString.new(OpenSSL::ASN1::Integer.new((2**8_200) - 3).to_der),
          ],
        ).to_der
      crafted_dsa_pem =
        "-----BEGIN PRIVATE KEY-----\n#{[crafted_dsa_der].pack("m")}-----END PRIVATE KEY-----\n"
      oversized_rsa_der =
        OpenSSL::ASN1::Sequence.new(
          [OpenSSL::ASN1::Integer.new((2**8193) + 1), OpenSSL::ASN1::Integer.new(65_537)],
        ).to_der
      oversized_rsa_pem =
        "-----BEGIN RSA PUBLIC KEY-----\n#{[oversized_rsa_der].pack("m")}-----END RSA PUBLIC KEY-----\n"
      invalid_inputs = [
        key.to_pem,
        crafted_dsa_pem,
        key.public_key.to_der,
        "#{public_key_pem}\n#{public_key_pem}",
        ec_public_pem,
        oversized_rsa_pem,
      ]

      invalid_inputs.each do |invalid|
        expect { described_class.parse_public_key!(invalid) }.to raise_error(
          Discourse::InvalidParameters,
        )
      end
    end

    it "rejects RSA keys whose public exponent exceeds MAX_RSA_EXPONENT_BITS" do
      oversized_exponent_der =
        OpenSSL::ASN1::Sequence.new(
          [OpenSSL::ASN1::Integer.new(key.public_key.n), OpenSSL::ASN1::Integer.new((2**33) + 1)],
        ).to_der
      oversized_exponent_pem =
        "-----BEGIN RSA PUBLIC KEY-----\n#{[oversized_exponent_der].pack("m")}-----END RSA PUBLIC KEY-----\n"

      expect { described_class.parse_public_key!(oversized_exponent_pem) }.to raise_error(
        Discourse::InvalidParameters,
      )
    end
  end

  describe ".validate_payload_size!" do
    it "allows payloads that fit the key and padding" do
      expect { described_class.validate_payload_size!("short", key.public_key) }.not_to raise_error
    end

    it "raises when payloads are too large" do
      expect { described_class.validate_payload_size!("x" * 300, key.public_key) }.to raise_error(
        Discourse::InvalidParameters,
      )
    end
  end

  describe ".encrypt!" do
    it "encrypts using the requested padding" do
      encrypted = described_class.encrypt!(key.public_key, "secret", padding: "oaep")

      expect(encrypted).to be_present
      expect(encrypted).not_to eq("secret")
    end

    it "raises an invalid parameter error when encryption fails" do
      public_key = key.public_key
      allow(public_key).to receive(:encrypt).and_raise(OpenSSL::PKey::PKeyError)

      expect { described_class.encrypt!(public_key, "secret") }.to raise_error(
        Discourse::InvalidParameters,
      )
    end
  end
end
