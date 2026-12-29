# frozen_string_literal: true

class UserApiKey::DeviceAuth::Crypto
  PUBLIC_KEY_PEM_REGEX =
    %r{\A[ \t\r\n]*-----BEGIN ((?:RSA )?PUBLIC KEY)-----\r?\n[A-Za-z0-9+/=\r\n]+-----END \1-----[ \t\r\n]*\z}
  MAX_RSA_EXPONENT_BITS = 32

  def self.parse_public_key!(value)
    # OpenSSL::PKey::RSA.new(Integer) generates a keypair instead of parsing,
    # and passing raw DER or PRIVATE KEY PEMs invokes OpenSSL's generic private
    # key decoders before checking the key type.
    if !value.is_a?(String) || !value.valid_encoding? || !value.encoding.ascii_compatible? ||
         value.bytesize > UserApiKey::DeviceAuth::MAX_DEVICE_PUBLIC_KEY_LENGTH ||
         !PUBLIC_KEY_PEM_REGEX.match?(value)
      raise Discourse::InvalidParameters.new(:public_key)
    end

    key = OpenSSL::PKey::RSA.new(value)
    if !key.public? || key.private? || key.n <= 0 || key.e <= 0 ||
         key.n.num_bits > UserApiKey::DeviceAuth::MAX_DEVICE_RSA_BITS ||
         key.e.num_bits > MAX_RSA_EXPONENT_BITS
      raise Discourse::InvalidParameters.new(:public_key)
    end

    key
  rescue OpenSSL::PKey::PKeyError, TypeError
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
