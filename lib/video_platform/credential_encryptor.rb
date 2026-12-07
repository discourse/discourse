# frozen_string_literal: true

module VideoPlatform
  class CredentialEncryptor
    PURPOSE = "video_provider_credentials"
    SALT = "discourse-video-provider-credentials-v1"

    def self.encrypt(hash)
      return nil if hash.blank?
      encryptor.encrypt_and_sign(hash.deep_stringify_keys.to_json, purpose: PURPOSE)
    end

    def self.decrypt(ciphertext)
      return {} if ciphertext.blank?
      raw = encryptor.decrypt_and_verify(ciphertext, purpose: PURPOSE)
      return {} if raw.blank?
      JSON.parse(raw).with_indifferent_access
    rescue ActiveSupport::MessageEncryptor::InvalidMessage,
           ActiveSupport::MessageVerifier::InvalidSignature,
           JSON::ParserError
      {}
    end

    def self.encryptor
      ActiveSupport::MessageEncryptor.new(key_for(secret_base), cipher: "aes-256-gcm")
    end

    # Deriving the key is slow by design, and credentials are read while pages are rendered.
    def self.key_for(secret)
      @keys ||= {}
      @keys[secret] ||= begin
        key_len = ActiveSupport::MessageEncryptor.key_len("aes-256-gcm")
        ActiveSupport::KeyGenerator.new(secret).generate_key(SALT, key_len)
      end
    end

    def self.secret_base
      Rails.application.secret_key_base.presence || GlobalSetting.safe_secret_key_base
    end
  end
end
