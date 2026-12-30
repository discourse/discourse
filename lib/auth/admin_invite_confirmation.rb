# frozen_string_literal: true

module Auth
  module AdminInviteConfirmation
    RECENT_CONFIRMATION_KEY = "admin-invite-recent-confirmation"
    CHALLENGE_KEY = "admin-invite-challenge"
    CHALLENGE_LIFETIME = 15.minutes
    TRIAL_DURATION = 14.days
    RECENT_CONFIRMATION_LIFETIME = 12.hours

    def self.start!(request, token, operation)
      id = SecureRandom.hex
      request.server_session.set(
        CHALLENGE_KEY,
        [id, token.id, operation, nil],
        expires: CHALLENGE_LIFETIME,
      )
      id
    end

    def self.mark_confirmed!(request, user, token, local:, origin:)
      unless user.admin? && user.upcoming_change_enabled?(:admin_confirm_admin_invite_improvements)
        return
      end

      if trial?
        request.server_session.set(
          RECENT_CONFIRMATION_KEY,
          [token.id, local, Time.current.to_i],
          expires: RECENT_CONFIRMATION_LIFETIME,
        )
      end

      id = challenge_id_from_origin(origin)
      return if !id

      challenge = request.server_session[CHALLENGE_KEY]
      return if !challenge || challenge[0] != id || challenge[1] != token.id

      request.server_session.compare_and_set(
        CHALLENGE_KEY,
        expected: challenge,
        replacement: [id, token.id, challenge[2], local],
      )
    end

    def self.authorize!(request, token, operation, challenge_id:)
      if challenge_id.present?
        challenge = request.server_session[CHALLENGE_KEY]
        return false if !challenge

        id, token_id, pending_operation, local = challenge
        return false if id != challenge_id || token_id != token.id || pending_operation != operation
        return false if local.nil? || !confirmation_method_available?(local:)

        request.server_session.compare_and_set(CHALLENGE_KEY, expected: challenge, replacement: nil)
      elsif trial?
        token_id, local, confirmed_at = request.server_session[RECENT_CONFIRMATION_KEY]
        token_id == token.id && confirmed_at.to_i > RECENT_CONFIRMATION_LIFETIME.ago.to_i &&
          confirmation_method_available?(local:)
      end
    end

    def self.trial?
      created_at = Discourse.site_creation_date
      created_at && created_at <= Time.current && Time.current < created_at + TRIAL_DURATION
    end
    private_class_method :trial?

    def self.confirmation_method_available?(local:)
      !SiteSetting.enable_discourse_connect && (!local || SiteSetting.enable_local_logins)
    end
    private_class_method :confirmation_method_available?

    def self.challenge_id_from_origin(origin)
      return if origin.blank?

      uri = URI.parse(origin)
      unless uri.host.nil? && uri.scheme.nil? && uri.path == Discourse.base_path("/new-invite")
        return
      end

      Rack::Utils.parse_query(uri.query)["admin_invite_confirmation"]
    rescue URI::Error, ArgumentError
      nil
    end
    private_class_method :challenge_id_from_origin
  end
end
