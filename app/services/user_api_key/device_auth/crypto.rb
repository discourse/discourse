# frozen_string_literal: true

class UserApiKey::DeviceAuth::Crypto
  MAX_PUBLIC_KEY_BYTES = 4_096
  MAX_RSA_BITS = UserApiKey::DeviceAuth::MAX_DEVICE_RSA_BITS
  PUBLIC_KEY_PEM_PATTERN =
    %r{\A-----BEGIN (?:RSA )?PUBLIC KEY-----\r?\n[A-Za-z0-9+/\r\n=]+\r?\n-----END (?:RSA )?PUBLIC KEY-----\z}

  def self.parse_public_key!(value)
    # OpenSSL::PKey::RSA.new(Integer) generates a keypair of that bit length
    # instead of parsing one, so only strings may reach it.
    if !value.is_a?(String) || value.bytesize > MAX_PUBLIC_KEY_BYTES || !value.valid_encoding? ||
         !PUBLIC_KEY_PEM_PATTERN.match?(value.strip)
      raise Discourse::InvalidParameters.new(:public_key)
    end

    key = OpenSSL::PKey::RSA.new(value)
    if !key.public? || key.private? || key.n.num_bits > MAX_RSA_BITS
      raise Discourse::InvalidParameters.new(:public_key)
    end

    key
  rescue OpenSSL::PKey::RSAError, TypeError
    raise Discourse::InvalidParameters.new(:public_key)
  end

  def self.validate_payload_size!(payload, public_key, padding: nil)
    key_size_bytes = public_key.n.num_bytes
    max_payload_size =
      if padding == "oaep"
        key_size_bytes - 2 * 20 - 2
      else
        key_size_bytes - 11
      end

    if payload.bytesize > max_payload_size
      padding_name = padding == "oaep" ? "OAEP" : "PKCS#1"
      raise Discourse::InvalidParameters.new(
              "Payload too large for #{padding_name} encryption with this key size. " \
                "Maximum: #{max_payload_size} bytes, got: #{payload.bytesize} bytes. " \
                "Try using a shorter nonce or a larger RSA key (minimum 2048-bit recommended).",
            )
    end
  end

  def self.encrypt!(public_key, data, padding: nil)
    padding_mode = padding == "oaep" ? "oaep" : "pkcs1"
    public_key.encrypt(data, { "rsa_padding_mode" => padding_mode })
  rescue OpenSSL::PKey::PKeyError, OpenSSL::PKey::RSAError
    raise Discourse::InvalidParameters.new(:public_key)
  end
end
