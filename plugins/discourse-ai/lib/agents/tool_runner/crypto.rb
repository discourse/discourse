# frozen_string_literal: true

module DiscourseAi
  module Agents
    class ToolRunner
      # Crypto callbacks are intentionally NOT wrapped in `in_attached_function`.
      # That flag pauses the execution-time budget during *external* waits
      # (HTTP, LLM, sleep). Crypto is pure CPU work — it is the script's own
      # processing time and must count against the runner's timeout.
      module Crypto
        MAX_CRYPTO_INPUT_BYTES = 10_000_000
        MAX_RSA_KEY_BITS = 4096

        def attach_crypto(host_functions)
          # HMAC functions — hex output
          host_functions.attach(
            "_crypto_hmac_sha256_hex",
            ->(key, data) do
              key = crypto_input(key)
              data = crypto_input(data)
              validate_crypto_input!(key, data)
              OpenSSL::HMAC.hexdigest("SHA256", key, data)
            end,
            max_calls: 500,
          )

          host_functions.attach(
            "_crypto_hmac_sha1_hex",
            ->(key, data) do
              key = crypto_input(key)
              data = crypto_input(data)
              validate_crypto_input!(key, data)
              OpenSSL::HMAC.hexdigest("SHA1", key, data)
            end,
            max_calls: 500,
          )

          # HMAC functions — base64 output
          host_functions.attach(
            "_crypto_hmac_sha256_base64",
            ->(key, data) do
              key = crypto_input(key)
              data = crypto_input(data)
              validate_crypto_input!(key, data)
              Base64.strict_encode64(OpenSSL::HMAC.digest("SHA256", key, data))
            end,
            max_calls: 500,
          )

          host_functions.attach(
            "_crypto_hmac_sha1_base64",
            ->(key, data) do
              key = crypto_input(key)
              data = crypto_input(data)
              validate_crypto_input!(key, data)
              Base64.strict_encode64(OpenSSL::HMAC.digest("SHA1", key, data))
            end,
            max_calls: 500,
          )

          # Hash functions — hex output
          host_functions.attach(
            "_crypto_sha256_hex",
            ->(data) do
              data = crypto_input(data)
              validate_crypto_input!(data)
              Digest::SHA256.hexdigest(data)
            end,
            max_calls: 500,
          )

          host_functions.attach(
            "_crypto_sha1_hex",
            ->(data) do
              data = crypto_input(data)
              validate_crypto_input!(data)
              Digest::SHA1.hexdigest(data)
            end,
            max_calls: 500,
          )

          host_functions.attach(
            "_crypto_md5_hex",
            ->(data) do
              data = crypto_input(data)
              validate_crypto_input!(data)
              Digest::MD5.hexdigest(data)
            end,
            max_calls: 500,
          )

          # Hash functions — base64 output
          host_functions.attach(
            "_crypto_sha256_base64",
            ->(data) do
              data = crypto_input(data)
              validate_crypto_input!(data)
              Base64.strict_encode64(Digest::SHA256.digest(data))
            end,
            max_calls: 500,
          )

          host_functions.attach(
            "_crypto_sha1_base64",
            ->(data) do
              data = crypto_input(data)
              validate_crypto_input!(data)
              Base64.strict_encode64(Digest::SHA1.digest(data))
            end,
            max_calls: 500,
          )

          host_functions.attach(
            "_crypto_md5_base64",
            ->(data) do
              data = crypto_input(data)
              validate_crypto_input!(data)
              Base64.strict_encode64(Digest::MD5.digest(data))
            end,
            max_calls: 500,
          )

          # Encoding utilities
          host_functions.attach(
            "_crypto_base64_encode",
            ->(text) do
              text = crypto_input(text)
              validate_crypto_input!(text)
              Base64.strict_encode64(text)
            end,
            max_calls: 500,
          )

          host_functions.attach(
            "_crypto_base64_decode",
            ->(base64) do
              base64 = base64.to_s
              validate_crypto_input!(base64)
              Base64.decode64(base64).force_encoding(Encoding::UTF_8).scrub
            end,
            max_calls: 500,
          )

          # URL-safe base64 (no padding) — common in JWTs
          host_functions.attach(
            "_crypto_base64_url_encode",
            ->(text) do
              text = crypto_input(text)
              validate_crypto_input!(text)
              Base64.urlsafe_encode64(text, padding: false)
            end,
            max_calls: 500,
          )

          host_functions.attach(
            "_crypto_base64_url_decode",
            ->(base64) do
              base64 = base64.to_s
              validate_crypto_input!(base64)
              # Tolerate input with or without padding
              padded = base64 + ("=" * ((4 - (base64.length % 4)) % 4))
              Base64.strict_encode64(Base64.urlsafe_decode64(padded))
            end,
            max_calls: 500,
          )

          # Uint8Array-returning hash variants — useful when the raw bytes are needed
          # (e.g. feeding into a signer, or concatenating with other binary data).
          host_functions.attach(
            "_crypto_sha256_bytes",
            ->(data) do
              data = crypto_input(data)
              validate_crypto_input!(data)
              Base64.strict_encode64(Digest::SHA256.digest(data))
            end,
            max_calls: 500,
          )

          host_functions.attach(
            "_crypto_sha1_bytes",
            ->(data) do
              data = crypto_input(data)
              validate_crypto_input!(data)
              Base64.strict_encode64(Digest::SHA1.digest(data))
            end,
            max_calls: 500,
          )

          host_functions.attach(
            "_crypto_hmac_sha256_bytes",
            ->(key, data) do
              key = crypto_input(key)
              data = crypto_input(data)
              validate_crypto_input!(key, data)
              Base64.strict_encode64(OpenSSL::HMAC.digest("SHA256", key, data))
            end,
            max_calls: 500,
          )

          host_functions.attach(
            "_crypto_hmac_sha1_bytes",
            ->(key, data) do
              key = crypto_input(key)
              data = crypto_input(data)
              validate_crypto_input!(key, data)
              Base64.strict_encode64(OpenSSL::HMAC.digest("SHA1", key, data))
            end,
            max_calls: 500,
          )

          # RSA PKCS1v15 signing — accepts PKCS8 or PKCS1 PEM private key
          host_functions.attach(
            "_crypto_sign_rsa_sha256",
            ->(pem_key, data) do
              pem_key = pem_key.to_s
              data = crypto_input(data)
              validate_crypto_input!(pem_key, data)
              key = rsa_signing_key(pem_key)
              Base64.strict_encode64(key.sign(OpenSSL::Digest.new("SHA256"), data))
            end,
            max_calls: 500,
          )

          host_functions.attach(
            "_crypto_sign_rsa_sha1",
            ->(pem_key, data) do
              pem_key = pem_key.to_s
              data = crypto_input(data)
              validate_crypto_input!(pem_key, data)
              key = rsa_signing_key(pem_key)
              Base64.strict_encode64(key.sign(OpenSSL::Digest.new("SHA1"), data))
            end,
            max_calls: 500,
          )

          # Cryptographically secure random bytes — useful for nonces / IVs
          host_functions.attach(
            "_crypto_random_bytes",
            ->(length) do
              length = length.to_i
              if length <= 0 || length > 1024
                raise QuickRacer::ScriptError, "randomBytes length must be between 1 and 1024"
              end
              Base64.strict_encode64(SecureRandom.random_bytes(length))
            end,
            max_calls: 500,
          )
        end

        private

        def rsa_signing_key(pem_key)
          key =
            begin
              OpenSSL::PKey::RSA.new(pem_key)
            rescue OpenSSL::PKey::RSAError
              raise QuickRacer::ScriptError, "Invalid RSA private key"
            end
          unless key.private?
            raise QuickRacer::ScriptError, "Expected an RSA private key for signing"
          end
          if key.n.num_bits > MAX_RSA_KEY_BITS
            raise QuickRacer::ScriptError,
                  "RSA keys over #{MAX_RSA_KEY_BITS} bits are not supported"
          end
          key
        end

        # The framework script sends a Uint8Array as { base64: "..." }.
        def crypto_input(value)
          return value.to_s unless value.is_a?(Hash) && value.key?("base64")
          Base64.strict_decode64(value["base64"].to_s)
        end

        def validate_crypto_input!(*inputs)
          inputs.each do |input|
            if input.bytesize > MAX_CRYPTO_INPUT_BYTES
              raise QuickRacer::ScriptError,
                    "Crypto input exceeds maximum size of #{MAX_CRYPTO_INPUT_BYTES} bytes"
            end
          end
        end
      end
    end
  end
end
