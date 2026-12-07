# frozen_string_literal: true

require "openssl"
require "base64"

module VideoPlatform
  class HmacSigner
    DEFAULT_TOLERANCE_SECONDS = 300

    # Computes HMAC-SHA256 hex digest over timestamp + "." + payload.
    def self.sign_request(secret:, timestamp:, payload:)
      OpenSSL::HMAC.hexdigest("SHA256", secret.to_s, "#{timestamp}.#{payload}")
    end

    # Verifies HMAC-SHA256 hex signature with replay window check.
    def self.verify_request?(
      secret:,
      timestamp:,
      payload:,
      signature:,
      tolerance: DEFAULT_TOLERANCE_SECONDS
    )
      return false if secret.blank? || timestamp.blank? || signature.blank?

      ts = timestamp.to_i
      return false if ts <= 0
      return false if (Time.now.to_i - ts).abs > tolerance

      expected = sign_request(secret: secret, timestamp: ts, payload: payload.to_s)
      ActiveSupport::SecurityUtils.secure_compare(expected, signature.to_s)
    end

    # Mints a compact signed token (base64url(json).base64url(hmac)) for scoped callbacks,
    # playback sessions, or CDN edge verification.
    def self.issue_token(payload:, secret:, expires_in:)
      data = payload.deep_stringify_keys.merge("exp" => Time.now.to_i + expires_in.to_i)
      encoded = Base64.urlsafe_encode64(data.to_json, padding: false)
      sig =
        Base64.urlsafe_encode64(
          OpenSSL::HMAC.digest("SHA256", secret.to_s, encoded),
          padding: false,
        )
      "#{encoded}.#{sig}"
    end

    # Verifies and decodes a token issued by `.issue_token`.
    def self.verify_token(token, secret:)
      return nil if token.blank? || secret.blank?

      encoded, sig = token.to_s.split(".", 2)
      return nil if encoded.blank? || sig.blank?

      expected_sig =
        Base64.urlsafe_encode64(
          OpenSSL::HMAC.digest("SHA256", secret.to_s, encoded),
          padding: false,
        )
      return nil unless ActiveSupport::SecurityUtils.secure_compare(expected_sig, sig)

      parsed = JSON.parse(Base64.urlsafe_decode64(encoded))
      return nil if parsed["exp"].to_i < Time.now.to_i

      parsed.with_indifferent_access
    rescue ArgumentError, JSON::ParserError
      nil
    end

    # Mints a path-scoped CDN edge token (Mode B):
    # signature = hex(HMAC-SHA256(secret, "#{path_prefix}:#{exp}"))
    def self.sign_cdn_path(path_prefix:, secret:, expires_in:)
      exp = Time.now.to_i + expires_in.to_i
      sig = OpenSSL::HMAC.hexdigest("SHA256", secret.to_s, "#{path_prefix}:#{exp}")
      { token: sig, exp: exp }
    end

    def self.verify_cdn_path?(path_prefix:, secret:, token:, exp:)
      return false if path_prefix.blank? || secret.blank? || token.blank?
      exp_i = exp.to_i
      return false if exp_i < Time.now.to_i

      expected = OpenSSL::HMAC.hexdigest("SHA256", secret.to_s, "#{path_prefix}:#{exp_i}")
      ActiveSupport::SecurityUtils.secure_compare(expected, token.to_s)
    end

    # Signs an RS256 JWT using a PEM-encoded RSA private key (used for Mux / Cloudflare Stream Mode A).
    def self.issue_rs256_jwt(payload:, private_key_pem:, header: {})
      jwt_header = { "alg" => "RS256", "typ" => "JWT" }.merge(header.deep_stringify_keys)
      encoded_header = Base64.urlsafe_encode64(jwt_header.to_json, padding: false)
      encoded_payload = Base64.urlsafe_encode64(payload.deep_stringify_keys.to_json, padding: false)
      signing_input = "#{encoded_header}.#{encoded_payload}"

      key = OpenSSL::PKey::RSA.new(with_line_breaks(private_key_pem))
      signature = key.sign(OpenSSL::Digest.new("SHA256"), signing_input)
      encoded_sig = Base64.urlsafe_encode64(signature, padding: false)
      "#{signing_input}.#{encoded_sig}"
    end

    def self.callback_secret
      derived_secret("discourse-video-callbacks-v1")
    end

    def self.playback_session_secret
      derived_secret("discourse-video-playback-v1")
    end

    # Key derivation is deliberately slow and these are read on every media request.
    def self.derived_secret(salt)
      secret_base = Rails.application.secret_key_base.presence || GlobalSetting.safe_secret_key_base
      @derived_secrets ||= {}
      @derived_secrets[[secret_base, salt]] ||= ActiveSupport::KeyGenerator
        .new(secret_base)
        .generate_key(salt, 32)
        .unpack1("H*")
    end
    private_class_method :derived_secret

    # A key pasted into a field of one line arrives without its line breaks, which a PEM
    # cannot be read without.
    def self.with_line_breaks(pem)
      pem = pem.to_s.strip
      return pem if pem.include?("\n")

      parts = pem.match(/\A(-----BEGIN [A-Z ]+-----)(.*?)(-----END [A-Z ]+-----)\z/)
      return pem if parts.nil?

      opening, body, closing = parts.captures
      "#{opening}\n#{body.gsub(/\s+/, "").scan(/.{1,64}/).join("\n")}\n#{closing}\n"
    end
    private_class_method :with_line_breaks
  end
end
