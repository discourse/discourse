# frozen_string_literal: true

module DiscourseMcp
  module OAuth
    # Dynamic client registration (RFC 7591), for apps that can't identify
    # themselves with a Client ID Metadata Document. Every client it registers
    # is public: it proves itself with PKCE rather than a secret, and nothing
    # it says about itself is verified.
    class ClientRegistration
      CLIENT_ID_PREFIX = "mcp-dcr-"
      MAX_REDIRECT_URIS = 20
      MAX_NAME_LENGTH = 255
      MAX_VALUE_LENGTH = 1_000
      # Methods that only prove a shared secret. RFC 7591 lets the server
      # replace a requested method, and such an app gets a public client.
      PUBLIC_AUTH_METHODS = %w[none client_secret_basic client_secret_post].freeze
      GRANT_TYPES = %w[authorization_code refresh_token].freeze
      RECORDED_FIELDS = %w[
        client_name
        redirect_uris
        token_endpoint_auth_method
        grant_types
        response_types
        scope
        client_uri
        software_id
        software_version
      ].freeze
      # Registrations nobody authorized, edited, or blocked are removed after this long.
      UNUSED_LIFETIME = 1.day

      class Error < StandardError
        attr_reader :code

        def initialize(code, description)
          @code = code
          super(description)
        end
      end

      # A registered client can't be tied to a domain, so registration follows
      # the metadata policy that lets any domain identify a client.
      def self.allowed?
        SiteSetting.mcp_oauth_dynamic_client_registration &&
          SiteSetting.mcp_oauth_client_id_metadata_policy == "any_domain"
      end

      def self.register!(metadata)
        if !metadata.is_a?(Hash)
          raise Error.new("invalid_client_metadata", "The request must be a JSON object.")
        end

        redirect_uris = redirect_uris(metadata["redirect_uris"])
        validate_authentication!(metadata)
        validate_flows!(metadata)
        recorded = recorded_metadata(metadata)
        name = client_name(metadata["client_name"], redirect_uris)

        yield if block_given?

        client =
          McpOauthClient.create!(
            client_id: "#{CLIENT_ID_PREFIX}#{SecureRandom.hex(16)}",
            name:,
            registration_type: "dcr",
            trust_state: "approved",
            redirect_uris:,
            metadata: recorded,
            metadata_hash: Digest::SHA256.hexdigest(JSON.generate(recorded)),
            last_seen_at: Time.zone.now,
          )

        {
          client_id: client.client_id,
          client_id_issued_at: client.created_at.to_i,
          client_name: client.name,
          redirect_uris: client.redirect_uris,
          grant_types: GRANT_TYPES,
          response_types: ["code"],
          token_endpoint_auth_method: "none",
        }
      end

      def self.unused
        McpOauthClient
          .where(registration_type: "dcr", admin_managed: false)
          .where.not(trust_state: "blocked")
          .where("created_at < ?", UNUSED_LIFETIME.ago)
          .where.not(id: McpOauthAuthorization.select(:mcp_oauth_client_id))
      end

      def self.redirect_uris(value)
        valid =
          value.is_a?(Array) && value.length.between?(1, MAX_REDIRECT_URIS) &&
            value.all? do |uri|
              uri.is_a?(String) && uri.length <= MAX_VALUE_LENGTH &&
                McpOauthClient.valid_redirect_uri?(uri)
            end
        if !valid
          raise Error.new(
                  "invalid_redirect_uri",
                  "Provide 1 to #{MAX_REDIRECT_URIS} redirect URIs that use HTTPS, or HTTP on a loopback address.",
                )
        end

        value.uniq
      end
      private_class_method :redirect_uris

      def self.validate_authentication!(metadata)
        method = metadata["token_endpoint_auth_method"]
        method = "none" if method.nil?
        if PUBLIC_AUTH_METHODS.exclude?(method) || !metadata["client_secret"].nil?
          raise Error.new(
                  "invalid_client_metadata",
                  "Only public clients can register. They use PKCE instead of a client secret.",
                )
        end
      end
      private_class_method :validate_authentication!

      def self.validate_flows!(metadata)
        grant_types = metadata["grant_types"]
        grant_types = ["authorization_code"] if grant_types.nil?
        response_types = metadata["response_types"]
        response_types = ["code"] if response_types.nil?
        if !grant_types.is_a?(Array) || grant_types.exclude?("authorization_code") ||
             !response_types.is_a?(Array) || response_types.exclude?("code")
          raise Error.new(
                  "invalid_client_metadata",
                  "Clients must use the authorization code flow with PKCE.",
                )
        end
      end
      private_class_method :validate_flows!

      # Keeps what an admin might want to see, bounded, and drops the rest.
      def self.recorded_metadata(metadata)
        metadata
          .slice(*RECORDED_FIELDS)
          .filter_map do |key, value|
            case value
            when String
              reject_null_bytes!(value)
              [key, value.truncate(MAX_VALUE_LENGTH)]
            when Array
              strings = value.grep(String).first(MAX_REDIRECT_URIS)
              strings.each { |item| reject_null_bytes!(item) }
              [key, strings.map { |item| item.truncate(MAX_VALUE_LENGTH) }]
            end
          end
          .to_h
      end
      private_class_method :recorded_metadata

      def self.reject_null_bytes!(value)
        if value.include?("\u0000")
          raise Error.new("invalid_client_metadata", "Metadata values must not contain null bytes.")
        end
      end
      private_class_method :reject_null_bytes!

      def self.client_name(value, redirect_uris)
        name = value.is_a?(String) ? value.strip : ""
        name = URI.parse(redirect_uris.first).host if name.blank?
        name.truncate(MAX_NAME_LENGTH)
      end
      private_class_method :client_name
    end

    class ClientResolver
      MAX_METADATA_BYTES = 64.kilobytes
      METADATA_CACHE_TTL = 1.hour
      METADATA_REQUESTS_PER_MINUTE = 10
      METADATA_HOST_REQUESTS_PER_MINUTE = 30

      def self.resolve!(client_id, force: false, user:)
        existing = McpOauthClient.find_by(client_id: client_id)
        raise Discourse::InvalidAccess if existing&.blocked?
        return existing if existing&.registration_type == "pre_registered" && existing.approved?
        if existing&.registration_type == "dcr"
          raise Discourse::InvalidAccess if !allowed_by_current_policy?(existing)
          return existing
        end
        if SiteSetting.mcp_oauth_client_id_metadata_policy == "disabled"
          raise Discourse::InvalidAccess
        end

        uri = URI.parse(client_id.to_s)
        raise Discourse::InvalidAccess if !valid_client_id_uri?(uri)
        if SiteSetting.mcp_oauth_client_id_metadata_policy == "approved_domains" &&
             !approved_domain?(uri.host)
          raise Discourse::InvalidAccess
        end
        return existing if !force && existing&.approved? && existing.metadata_expires_at&.future?

        enforce_rate_limits!(user, uri.host)
        metadata = fetch_metadata(uri)
        validate_metadata!(metadata, client_id)
        metadata_hash = Digest::SHA256.hexdigest(JSON.generate(canonicalize(metadata)))
        trust_state = trust_state_for(uri.host)
        client = existing || McpOauthClient.new(client_id: client_id)

        McpOauthClient.transaction do
          client.lock! if client.persisted?
          raise Discourse::InvalidAccess if client.blocked?
          previous_hash = client.metadata_hash
          unless client.admin_managed?
            client.assign_attributes(
              name: metadata["client_name"].presence || uri.host,
              redirect_uris: metadata["redirect_uris"],
            )
          end
          client.assign_attributes(
            registration_type: "cimd",
            trust_state: trust_state,
            metadata_uri: client_id,
            metadata_hash: metadata_hash,
            metadata_expires_at: METADATA_CACHE_TTL.from_now,
            metadata: metadata,
            last_seen_at: Time.zone.now,
          )
          client.save!
          if previous_hash.present? && previous_hash != metadata_hash
            client.authorizations.active.find_each do |authorization|
              authorization.update!(status: "consent_required")
              authorization
                .access_tokens
                .where(revoked_at: nil)
                .update_all(revoked_at: Time.zone.now)
              authorization
                .refresh_tokens
                .where(revoked_at: nil)
                .update_all(revoked_at: Time.zone.now)
            end
          end
        end
        raise Discourse::InvalidAccess if !client.approved?
        client
      rescue URI::InvalidURIError, JSON::ParserError, FinalDestination::RequestError
        raise Discourse::InvalidAccess
      end

      def self.allowed_by_current_policy?(client)
        return client.approved? if client.registration_type == "pre_registered"
        return client.approved? && ClientRegistration.allowed? if client.registration_type == "dcr"
        return false if client.registration_type != "cimd" || !client.approved?

        case SiteSetting.mcp_oauth_client_id_metadata_policy
        when "any_domain"
          true
        when "approved_domains"
          approved_domain?(URI.parse(client.client_id).host)
        else
          false
        end
      rescue URI::InvalidURIError
        false
      end

      def self.revoke_disallowed_clients!
        McpOauthClient
          .where(registration_type: "cimd", trust_state: "approved")
          .in_batches do |clients|
            disallowed_ids =
              clients.select { |client| !allowed_by_current_policy?(client) }.map(&:id)
            next if disallowed_ids.empty?

            McpOauthClient.transaction do
              McpOauthAuthorization.require_consent!(client_ids: disallowed_ids)
              McpOauthClient.where(id: disallowed_ids).update_all(
                trust_state: "pending",
                updated_at: Time.zone.now,
              )
            end
          end

        return if ClientRegistration.allowed?

        McpOauthClient
          .where(registration_type: "dcr")
          .in_batches do |clients|
            McpOauthAuthorization.require_consent!(client_ids: clients.pluck(:id))
          end
      end

      def self.valid_client_id_uri?(uri)
        path_has_dot_segment =
          uri.path.split("/", -1).any? { |segment| %w[. ..].include?(segment.gsub(/%2e/i, ".")) }
        uri.scheme == "https" && uri.host.present? && uri.userinfo.blank? && uri.fragment.blank? &&
          uri.path.present? && uri.path != "/" && !path_has_dot_segment
      end
      private_class_method :valid_client_id_uri?

      def self.enforce_rate_limits!(user, host)
        normalized_host = host.downcase.delete_suffix(".")
        RateLimiter.new(
          user,
          "mcp-cimd-metadata",
          METADATA_REQUESTS_PER_MINUTE,
          1.minute,
          apply_limit_to_staff: true,
        ).performed!
        RateLimiter.new(
          nil,
          "mcp-cimd-metadata-host-#{Digest::SHA256.hexdigest(normalized_host)}",
          METADATA_HOST_REQUESTS_PER_MINUTE,
          1.minute,
          apply_limit_to_staff: true,
        ).performed!
      end
      private_class_method :enforce_rate_limits!

      def self.fetch_metadata(uri)
        body = +""
        status = nil
        content_type = nil
        completed =
          FinalDestination
            .new(uri.to_s, validate_uri: true, max_redirects: 0)
            .get do |response, chunk, _resolved_uri|
              status = response.code.to_i
              content_type = response["Content-Type"]
              body << chunk if chunk
              raise Discourse::InvalidAccess if body.bytesize > MAX_METADATA_BYTES
            end
        if !completed || status != 200 ||
             !content_type.to_s.match?(%r{\Aapplication/(?:[a-z0-9.+-]+\+)?json\b}i)
          raise Discourse::InvalidAccess
        end

        parsed = JSON.parse(body)
        raise Discourse::InvalidAccess if !parsed.is_a?(Hash)
        parsed
      end
      private_class_method :fetch_metadata

      def self.validate_metadata!(metadata, client_id)
        redirect_uris = metadata["redirect_uris"]
        valid =
          metadata["client_id"] == client_id && metadata["client_name"].is_a?(String) &&
            metadata["client_name"].bytesize <= 255 && redirect_uris.is_a?(Array) &&
            redirect_uris.present? && redirect_uris.length <= 20 &&
            supports_public_client_authentication?(metadata) && !metadata.key?("client_secret") &&
            !metadata.key?("client_secret_expires_at") &&
            redirect_uris.all? do |value|
              value.is_a?(String) && McpOauthClient.valid_redirect_uri?(value)
            end
        raise Discourse::InvalidAccess if !valid
      end
      private_class_method :validate_metadata!

      def self.supports_public_client_authentication?(metadata)
        preferred_method = metadata.fetch("token_endpoint_auth_method", "none")
        supported_methods = metadata["token_endpoint_auth_methods_supported"]
        return preferred_method == "none" if supported_methods.nil?

        supported_methods.is_a?(Array) &&
          supported_methods.all? { |method| method.is_a?(String) } &&
          supported_methods.include?(preferred_method) && supported_methods.include?("none")
      end
      private_class_method :supports_public_client_authentication?

      def self.canonicalize(value)
        case value
        when Hash
          value.keys.sort.to_h { |key| [key, canonicalize(value[key])] }
        when Array
          value.map { |item| canonicalize(item) }
        else
          value
        end
      end
      private_class_method :canonicalize

      def self.trust_state_for(host)
        case SiteSetting.mcp_oauth_client_id_metadata_policy
        when "any_domain"
          "approved"
        when "approved_domains"
          approved_domain?(host) ? "approved" : "pending"
        else
          "pending"
        end
      end
      private_class_method :trust_state_for

      def self.approved_domain?(host)
        SiteSetting
          .mcp_oauth_client_id_metadata_domains
          .split("|")
          .any? { |domain| domain.casecmp?(host) }
      end
      private_class_method :approved_domain?
    end

    class AuthorizationGrant
      def self.grantable_scopes(user:, requested_scopes:)
        scopes = Array(requested_scopes).map(&:to_s).uniq
        if !scopes.include?(DiscourseMcp::INITIAL_SCOPE)
          raise Discourse::InvalidAccess.new(
                  nil,
                  nil,
                  custom_message: "mcp.oauth.missing_required_scope",
                  custom_message_params: {
                    scope_id: DiscourseMcp::INITIAL_SCOPE,
                  },
                )
        end

        scopes & DiscourseMcp::Access.eligible_scopes(user)
      end

      def self.create!(user:, client:, redirect_uri:, requested_scopes:)
        if !SiteSetting.mcp_server_enabled || !DiscourseMcp::Access.allowed?(user)
          raise Discourse::InvalidAccess
        end
        if !ClientResolver.allowed_by_current_policy?(client) ||
             !client.allows_redirect_uri?(redirect_uri)
          raise Discourse::InvalidAccess
        end

        scopes = grantable_scopes(user:, requested_scopes:)

        authorization =
          McpOauthAuthorization.find_or_initialize_by(user: user, client: client, revoked_at: nil)
        McpOauthAuthorization.transaction do
          authorization.lock! if authorization.persisted?
          if authorization.persisted?
            authorization.access_tokens.where(revoked_at: nil).update_all(revoked_at: Time.zone.now)
            authorization
              .refresh_tokens
              .where(revoked_at: nil)
              .update_all(revoked_at: Time.zone.now)
            authorization.grant_version += 1
          end
          authorization.assign_attributes(
            resource: DiscourseMcp.resource_url,
            status: "active",
            client_metadata_hash: client.metadata_hash,
            consented_at: Time.zone.now,
          )
          authorization.save!
          authorization.scope_records.delete_all
          scopes.each { |scope| authorization.scope_records.create!(name: scope) }
        end
        authorization
      end
    end

    class TokenIssuer
      PKCE_VERIFIER_PATTERN = /\A[A-Za-z0-9\-._~]{43,128}\z/

      def self.exchange_code!(code:, client_id:, redirect_uri:, code_verifier:, resource:)
        code_record =
          McpOauthAuthorizationCode.find_by(code_hash: McpOauthAuthorizationCode.digest(code))
        raise Discourse::InvalidAccess if code_record.blank?

        access_token = nil
        refresh_token = nil
        scopes = nil
        code_record.with_lock do
          if code_record.consumed_at.present? || code_record.expires_at <= Time.zone.now
            raise Discourse::InvalidAccess
          end

          authorization = code_record.authorization
          raise Discourse::InvalidAccess if authorization.blank?
          raise Discourse::InvalidAccess if authorization.client.client_id != client_id
          raise Discourse::InvalidAccess if code_record.redirect_uri != redirect_uri
          if code_record.resource != resource || resource != DiscourseMcp.resource_url
            raise Discourse::InvalidAccess
          end
          if !secure_compare_challenge(code_record.code_challenge, code_verifier)
            raise Discourse::InvalidAccess
          end
          validate_authorization!(
            authorization,
            scopes: code_record.scopes,
            grant_version: code_record.grant_version,
          )

          scopes = code_record.scopes
          code_record.update!(consumed_at: Time.zone.now)
          access_token = McpOauthAccessToken.issue!(authorization: authorization, scopes: scopes)
          refresh_token, = McpOauthRefreshToken.issue!(authorization: authorization, scopes: scopes)
        end
        token_response(access_token, refresh_token, scopes)
      end

      def self.refresh!(refresh_token:, client_id:, resource:, requested_scopes: nil)
        record =
          McpOauthRefreshToken.find_by(token_hash: McpOauthRefreshToken.digest(refresh_token))
        raise Discourse::InvalidAccess if record.blank?

        replayed = false
        access_token = nil
        new_refresh_token = nil
        scopes = nil
        record.with_lock do
          if record.consumed_at.present?
            record.revoke_family!
            replayed = true
            next
          end

          if record.revoked_at.present? || record.expires_at <= Time.zone.now
            raise Discourse::InvalidAccess
          end
          authorization = record.authorization
          if authorization.client.client_id != client_id || authorization.resource != resource
            raise Discourse::InvalidAccess
          end

          scopes =
            (
              if requested_scopes.present?
                Array(requested_scopes).map(&:to_s).uniq
              else
                record.scopes
              end
            )
          if !scopes.include?(DiscourseMcp::INITIAL_SCOPE) || (scopes - record.scopes).present?
            raise Discourse::InvalidAccess
          end
          validate_authorization!(
            authorization,
            scopes: scopes,
            grant_version: record.grant_version,
          )

          access_token = McpOauthAccessToken.issue!(authorization: authorization, scopes: scopes)
          new_refresh_token, =
            McpOauthRefreshToken.issue!(
              authorization: authorization,
              scopes: scopes,
              family_id: record.family_id,
              parent: record,
            )
        end
        raise Discourse::InvalidAccess if replayed

        token_response(access_token, new_refresh_token, scopes)
      end

      def self.revoke!(token)
        digest = McpOauthAccessToken.digest(token)
        access = McpOauthAccessToken.find_by(token_hash: digest)
        return access.update!(revoked_at: Time.zone.now) if access

        refresh = McpOauthRefreshToken.find_by(token_hash: digest)
        refresh&.revoke_family!
      end

      def self.token_response(access_token, refresh_token, scopes)
        {
          access_token: access_token,
          token_type: "Bearer",
          expires_in: SiteSetting.mcp_access_token_lifetime_minutes.minutes.to_i,
          refresh_token: refresh_token,
          scope: scopes.join(" "),
        }
      end
      private_class_method :token_response

      def self.validate_authorization!(authorization, scopes:, grant_version:)
        status =
          AuthorizationStatus.for(
            [authorization],
            scopes_by_authorization_id: {
              authorization.id => scopes,
            },
          ).fetch(authorization.id)
        authorization.update!(status: "consent_required") if status == "consent_required"
        raise Discourse::InvalidAccess if status != "active"
        raise Discourse::InvalidAccess if grant_version != authorization.grant_version
        raise Discourse::InvalidAccess if (scopes - authorization.scopes).present?
      end
      private_class_method :validate_authorization!

      def self.secure_compare_challenge(expected, verifier)
        return false if !PKCE_VERIFIER_PATTERN.match?(verifier.to_s)

        actual = Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false)
        expected.bytesize == actual.bytesize &&
          ActiveSupport::SecurityUtils.secure_compare(expected, actual)
      end
      private_class_method :secure_compare_challenge
    end
  end
end
