# frozen_string_literal: true

class UserApiKey::DeviceAuth::Crypto
  PUBLIC_KEY_PEM_REGEX =
    %r{\A[ \t\r\n]*-----BEGIN ((?:RSA )?PUBLIC KEY)-----\r?\n([A-Za-z0-9+/=\r\n]+)-----END \1-----[ \t\r\n]*\z}
  RSA_ENCRYPTION_OID = "1.2.840.113549.1.1.1"
  MAX_RSA_EXPONENT_BITS = 32

  def self.parse_public_key!(value)
    # OpenSSL::PKey::RSA.new(Integer) generates a keypair of that bit length
    # instead of parsing one, so only strings may reach it.
    if !value.is_a?(String) || !value.valid_encoding? || !value.encoding.ascii_compatible? ||
         value.bytesize > UserApiKey::DeviceAuth::MAX_DEVICE_PUBLIC_KEY_LENGTH
      raise Discourse::InvalidParameters.new(:public_key)
    end

    match = PUBLIC_KEY_PEM_REGEX.match(value)
    raise Discourse::InvalidParameters.new(:public_key) if match.nil?

    der = Base64.strict_decode64(match[2].delete("\r\n"))
    raise Discourse::InvalidParameters.new(:public_key) if !valid_rsa_public_key_der?(match[1], der)

    key = OpenSSL::PKey::RSA.new(der)
    if !key.public? || key.private? || key.n.num_bits > UserApiKey::DeviceAuth::MAX_DEVICE_RSA_BITS
      raise Discourse::InvalidParameters.new(:public_key)
    end

    key
  rescue ArgumentError, OpenSSL::PKey::RSAError, TypeError
    raise Discourse::InvalidParameters.new(:public_key)
  end

  def self.valid_rsa_public_key_der?(label, der)
    nodes = OpenSSL::ASN1.decode_all(der)
    return false if nodes.length != 1

    root = nodes.first
    return false unless root.is_a?(OpenSSL::ASN1::Sequence)

    rsa_key =
      if label == "RSA PUBLIC KEY"
        root
      else
        return false unless root.value.length == 2

        algorithm_id, subject_public_key = root.value
        return false unless valid_rsa_algorithm_id?(algorithm_id)
        return false unless subject_public_key.is_a?(OpenSSL::ASN1::BitString)
        return false unless subject_public_key.unused_bits == 0

        inner_nodes = OpenSSL::ASN1.decode_all(subject_public_key.value)
        return false if inner_nodes.length != 1

        inner_nodes.first
      end

    valid_rsa_public_key_sequence?(rsa_key)
  rescue OpenSSL::ASN1::ASN1Error
    false
  end
  private_class_method :valid_rsa_public_key_der?

  def self.valid_rsa_algorithm_id?(node)
    return false unless node.is_a?(OpenSSL::ASN1::Sequence)
    return false unless node.value.length.between?(1, 2)

    oid = node.value[0]
    return false unless oid.is_a?(OpenSSL::ASN1::ObjectId) && oid.oid == RSA_ENCRYPTION_OID

    node.value.length == 1 || node.value[1].is_a?(OpenSSL::ASN1::Null)
  end
  private_class_method :valid_rsa_algorithm_id?

  def self.valid_rsa_public_key_sequence?(node)
    return false unless node.is_a?(OpenSSL::ASN1::Sequence) && node.value.length == 2

    modulus, exponent = node.value
    unless modulus.is_a?(OpenSSL::ASN1::Integer) && exponent.is_a?(OpenSSL::ASN1::Integer)
      return false
    end

    max_bits = UserApiKey::DeviceAuth::MAX_DEVICE_RSA_BITS
    modulus.value > 0 && modulus.value.num_bits <= max_bits && exponent.value > 0 &&
      exponent.value.num_bits <= MAX_RSA_EXPONENT_BITS
  end
  private_class_method :valid_rsa_public_key_sequence?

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
