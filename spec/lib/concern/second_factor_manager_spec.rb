# frozen_string_literal: true

RSpec.describe SecondFactorManager do
  fab!(:user)
  fab!(:user_second_factor_totp) { Fabricate(:user_second_factor_totp, user: user) }
  fab!(:user_security_key) do
    Fabricate(
      :user_security_key,
      user: user,
      public_key: valid_security_key_data[:public_key],
      credential_id: valid_security_key_data[:credential_id],
    )
  end
  fab!(:another_user, :user)

  fab!(:user_second_factor_backup)
  let(:user_backup) { user_second_factor_backup.user }

  describe "#totp" do
    it "returns the generated TOTP data" do
      totp = nil

      expect do totp = another_user.create_totp(enabled: true) end.to change {
        UserSecondFactor.count
      }.by(1)

      expect(totp.totp_object.issuer).to eq(SiteSetting.title)
      expect(totp.totp_object.secret).to eq(
        another_user.reload.user_second_factors.totps.first.data,
      )
    end
  end

  describe "#create_totp" do
    it "creates an enabled TOTP record" do
      second_factor = another_user.create_totp(enabled: true)

      expect(second_factor.method).to eq(UserSecondFactor.methods[:totp])
      expect(second_factor.data).to be_present
      expect(second_factor.enabled).to eq(true)
    end
  end

  describe "#totp_provisioning_uri" do
    it "returns the TOTP provisioning URI" do
      expect(user.user_second_factors.totps.first.totp_provisioning_uri).to eq(
        "otpauth://totp/#{SiteSetting.title}:#{ERB::Util.url_encode(user.email)}?secret=#{user_second_factor_totp.data}&issuer=#{SiteSetting.title}",
      )
    end

    it "removes a colon from the site title" do
      SiteSetting.title = "Spaceballs: The Discourse"
      expect(user.user_second_factors.totps.first.totp_provisioning_uri).to eq(
        "otpauth://totp/Spaceballs%20The%20Discourse:#{ERB::Util.url_encode(user.email)}?secret=#{user_second_factor_totp.data}&issuer=Spaceballs%20The%20Discourse",
      )
    end

    it "preserves words before a colon in the site title" do
      SiteSetting.title = "Our Spaceballs: The Discourse"
      expect(user.user_second_factors.totps.first.totp_provisioning_uri).to eq(
        "otpauth://totp/Our%20Spaceballs%20The%20Discourse:#{ERB::Util.url_encode(user.email)}?secret=#{user_second_factor_totp.data}&issuer=Our%20Spaceballs%20The%20Discourse",
      )
    end
  end

  describe "#authenticate_totp" do
    it "authenticates a token once" do
      freeze_time do
        expect(user.user_second_factors.totps.first.last_used).to eq(nil)

        token = user.user_second_factors.totps.first.totp_object.now

        expect(user.authenticate_totp(token)).to eq(true)
        expect(user.user_second_factors.totps.first.last_used).to eq_time(Time.zone.now)
        expect(user.authenticate_totp(token)).to eq(false)
      end
    end

    describe "when the token matches a drift-ahead step" do
      it "authenticates the token once and records the matched step" do
        freeze_time(Time.zone.parse("2026-11-06 12:00:00")) do
          token = user.user_second_factors.totps.first.totp_object.at(Time.zone.now + 30)

          expect(user.authenticate_totp(token)).to eq(true)
          expect(user.user_second_factors.totps.first.last_used).to eq_time(
            Time.zone.parse("2026-11-06 12:00:30"),
          )
          expect(user.authenticate_totp(token)).to eq(false)
        end
      end

      it "still rejects the token once the matched step becomes the current step" do
        token = nil

        freeze_time(Time.zone.parse("2026-11-06 12:00:00")) do
          token = user.user_second_factors.totps.first.totp_object.at(Time.zone.now + 30)

          expect(user.authenticate_totp(token)).to eq(true)
        end

        freeze_time(Time.zone.parse("2026-11-06 12:00:40")) do
          expect(user.authenticate_totp(token)).to eq(false)
        end
      end
    end

    describe "when token is blank" do
      it "rejects the token" do
        expect(user.authenticate_totp(nil)).to eq(false)
        expect(user.user_second_factors.totps.first.last_used).to eq(nil)
      end
    end

    describe "when token is invalid" do
      it "rejects the token" do
        expect(user.authenticate_totp("111111")).to eq(false)
        expect(user.user_second_factors.totps.first.last_used).to eq(nil)
      end
    end
  end

  describe "#totp_enabled?" do
    describe "when user does not have a second factor record" do
      it "returns false" do
        expect(another_user.totp_enabled?).to eq(false)
      end
    end

    describe "when user's second factor record is disabled" do
      it "returns false" do
        disable_totp
        expect(user.totp_enabled?).to eq(false)
      end
    end

    describe "when user's second factor record is enabled" do
      it "returns true" do
        expect(user.totp_enabled?).to eq(true)
      end
    end

    describe "when SSO is enabled" do
      it "returns false" do
        SiteSetting.discourse_connect_url = "http://someurl.com"
        SiteSetting.discourse_connect_secret = "x" * 10
        SiteSetting.enable_discourse_connect = true

        expect(user.totp_enabled?).to eq(false)
      end
    end

    describe "when local login is disabled" do
      it "returns true when enforce_second_factor_on_external_auth is enabled" do
        SiteSetting.enable_local_logins = false

        expect(user.totp_enabled?).to eq(true)
        expect(user.security_keys_enabled?).to eq(true)
      end

      it "returns false when enforce_second_factor_on_external_auth is disabled" do
        SiteSetting.enable_local_logins = false
        SiteSetting.enforce_second_factor_on_external_auth = false

        expect(user.totp_enabled?).to eq(false)
        expect(user.security_keys_enabled?).to eq(false)
      end
    end
  end

  describe "#has_multiple_second_factor_methods?" do
    context "when security keys and totp are enabled" do
      it "returns true" do
        expect(user.has_multiple_second_factor_methods?).to eq(true)
      end
    end

    context "if the totp gets disabled" do
      it "returns false" do
        disable_totp
        expect(user.has_multiple_second_factor_methods?).to eq(false)
      end
    end

    context "if the security key gets disabled" do
      it "returns false" do
        disable_security_key
        expect(user.has_multiple_second_factor_methods?).to eq(false)
      end
    end
  end

  describe "#only_security_keys_enabled?" do
    it "returns true if totp disabled and security key enabled" do
      disable_totp
      expect(user.only_security_keys_enabled?).to eq(true)
    end
  end

  describe "#only_totp_or_backup_codes_enabled?" do
    it "returns true if totp enabled and security key disabled" do
      disable_security_key
      expect(user.only_totp_or_backup_codes_enabled?).to eq(true)
    end
  end

  describe "#passkeys_available_as_second_factor?" do
    before { Fabricate(:passkey_with_random_credential, user: user) }

    it "is true by default when enable_passkeys is on" do
      expect(SiteSetting.allow_passkeys_for_2fa).to eq(true)
      expect(user.passkeys_available_as_second_factor?).to eq(true)
    end

    it "is false when the global enable_passkeys kill switch is off" do
      SiteSetting.enable_passkeys = false
      expect(user.passkeys_available_as_second_factor?).to eq(false)
    end

    it "is false when allow_passkeys_for_2fa is off" do
      SiteSetting.allow_passkeys_for_2fa = false
      expect(user.passkeys_available_as_second_factor?).to eq(false)
    end

    it "is true when local logins are disabled and external auth 2FA is enabled" do
      SiteSetting.enable_local_logins = false
      expect(user.passkeys_available_as_second_factor?).to eq(true)
    end

    it "is false when local logins and external auth 2FA are both disabled" do
      SiteSetting.enable_local_logins = false
      SiteSetting.enforce_second_factor_on_external_auth = false
      expect(user.passkeys_available_as_second_factor?).to eq(false)
    end

    it "is false when the user only has disabled passkeys" do
      user
        .security_keys
        .where(factor_type: UserSecurityKey.factor_types[:first_factor])
        .update_all(enabled: false)
      expect(user.passkeys_available_as_second_factor?).to eq(false)
    end

    it "is aliased as passkeys_for_2fa_enabled? for compatibility" do
      expect(user.passkeys_for_2fa_enabled?).to eq(true)
    end
  end

  describe "#authenticate_second_factor" do
    let(:params) { {} }
    let(:server_session) { ServerSession.new("some-prefix") }

    context "when neither security keys nor totp/backup codes are enabled" do
      before { disable_security_key && disable_totp }

      it "returns OK, because it doesn't need to authenticate" do
        expect(user.authenticate_second_factor(params, server_session).ok).to eq(true)
      end

      it "keeps used_2fa_method nil because no authentication is done" do
        expect(user.authenticate_second_factor(params, server_session).used_2fa_method).to eq(nil)
      end

      context "when the user has a passkey and allow_passkeys_for_2fa is enabled" do
        # Login and email-login forms submit second_factor_method: totp by default
        # even when no 2FA is enabled, so passkey-only users must pass through
        # unless the passkey method is explicitly submitted.
        before do
          SiteSetting.allow_passkeys_for_2fa = true
          Fabricate(:passkey_with_random_credential, user: user)
        end

        it "returns OK when no second_factor_method is submitted" do
          result = user.authenticate_second_factor(params, server_session)
          expect(result.ok).to eq(true)
          expect(result.used_2fa_method).to eq(nil)
        end

        it "validates the credential when the passkey method is submitted" do
          params_with_method = {
            second_factor_method: UserSecondFactor.methods[:passkey],
            second_factor_token: {
              credentialId: "missing",
            },
          }
          result = user.authenticate_second_factor(params_with_method, server_session)
          expect(result.ok).to eq(false)
        end

        it "returns OK with nil used_2fa_method when a non-passkey method is submitted" do
          %i[totp security_key].each do |method|
            result =
              user.authenticate_second_factor(
                { second_factor_method: UserSecondFactor.methods[method] },
                server_session,
              )
            expect(result.ok).to eq(true)
            expect(result.used_2fa_method).to eq(nil)
          end
        end

        it "only treats passkey as a valid second factor method for the user" do
          expect(
            user.valid_second_factor_method_for_user?(UserSecondFactor.methods[:passkey]),
          ).to eq(true)

          %i[totp security_key backup_codes].each do |method|
            expect(
              user.valid_second_factor_method_for_user?(UserSecondFactor.methods[method]),
            ).to eq(false)
          end
        end
      end
    end

    context "with the passkey ceremony" do
      let!(:passkey) do
        Fabricate(
          :user_security_key,
          user: user,
          credential_id: valid_passkey_data[:credential_id],
          public_key: valid_passkey_data[:public_key],
          factor_type: UserSecurityKey.factor_types[:first_factor],
        )
      end

      before do
        SiteSetting.allow_passkeys_for_2fa = true
        simulate_localhost_passkey_challenge
        DiscourseWebauthn.stage_challenge(user, server_session)
        DiscourseWebauthn.stubs(:origin).returns("http://localhost:3000")
      end

      context "when the passkey assertion is valid" do
        let(:params) do
          {
            second_factor_token: valid_passkey_auth_data,
            second_factor_method: UserSecondFactor.methods[:passkey],
          }
        end

        it "returns OK and sets used_2fa_method to passkey" do
          result = user.authenticate_second_factor(params, server_session)
          expect(result.ok).to eq(true)
          expect(result.used_2fa_method).to eq(UserSecondFactor.methods[:passkey])
        end
      end

      context "when a passkey assertion is posted as the security key method" do
        let(:params) do
          {
            second_factor_token: valid_passkey_auth_data,
            second_factor_method: UserSecondFactor.methods[:security_key],
          }
        end

        it "is rejected with an ownership error" do
          result = user.authenticate_second_factor(params, server_session)
          expect(result.ok).to eq(false)
          expect(result.error).to eq(I18n.t("webauthn.validation.ownership_error"))
        end
      end

      context "when a security key assertion is posted as the passkey method" do
        let(:params) do
          {
            second_factor_token: valid_security_key_auth_post_data,
            second_factor_method: UserSecondFactor.methods[:passkey],
          }
        end

        it "is rejected with an ownership error" do
          result = user.authenticate_second_factor(params, server_session)
          expect(result.ok).to eq(false)
          expect(result.error).to eq(I18n.t("webauthn.validation.ownership_error"))
        end
      end
    end

    context "when only security key is enabled" do
      before do
        disable_totp
        simulate_localhost_webauthn_challenge
        DiscourseWebauthn.stage_challenge(user, server_session)
        DiscourseWebauthn.stubs(:origin).returns("http://localhost:3000")
      end

      context "when security key params are valid" do
        let(:params) do
          {
            second_factor_token: valid_security_key_auth_post_data,
            second_factor_method: UserSecondFactor.methods[:security_key],
          }
        end

        it "returns OK" do
          expect(user.authenticate_second_factor(params, server_session).ok).to eq(true)
        end

        it "sets used_2fa_method to security keys" do
          expect(user.authenticate_second_factor(params, server_session).used_2fa_method).to eq(
            UserSecondFactor.methods[:security_key],
          )
        end
      end

      context "when security key params are invalid" do
        let(:params) do
          {
            second_factor_token: {
              signature: "bad",
              clientData: "bad",
              authenticatorData: "bad",
              credentialId: "bad",
            },
            second_factor_method: UserSecondFactor.methods[:security_key],
          }
        end

        it "returns not OK" do
          result = user.authenticate_second_factor(params, server_session)
          expect(result.ok).to eq(false)
          expect(result.error).to eq(I18n.t("webauthn.validation.not_found_error"))
          expect(result.used_2fa_method).to eq(nil)
        end
      end
    end

    context "when only totp is enabled" do
      before { disable_security_key }

      context "when totp is valid" do
        let(:params) do
          {
            second_factor_token: user.user_second_factors.totps.first.totp_object.now,
            second_factor_method: UserSecondFactor.methods[:totp],
          }
        end

        it "returns OK" do
          expect(user.authenticate_second_factor(params, server_session).ok).to eq(true)
        end

        it "sets used_2fa_method to totp" do
          expect(user.authenticate_second_factor(params, server_session).used_2fa_method).to eq(
            UserSecondFactor.methods[:totp],
          )
        end
      end

      context "when totp is invalid" do
        let(:params) do
          { second_factor_token: "blah", second_factor_method: UserSecondFactor.methods[:totp] }
        end

        it "returns not OK" do
          result = user.authenticate_second_factor(params, server_session)
          expect(result.ok).to eq(false)
          expect(result.error).to eq(I18n.t("login.invalid_second_factor_code"))
          expect(result.used_2fa_method).to eq(nil)
        end
      end
    end

    context "when both security keys and totp are enabled" do
      let(:invalid_method) { 99 }
      let(:method) { invalid_method }

      before do
        simulate_localhost_webauthn_challenge
        DiscourseWebauthn.stage_challenge(user, server_session)
        DiscourseWebauthn.stubs(:origin).returns("http://localhost:3000")
      end

      context "when method selected is invalid" do
        it "returns an error" do
          result = user.authenticate_second_factor(params, server_session)
          expect(result.ok).to eq(false)
          expect(result.error).to eq(I18n.t("login.invalid_second_factor_method"))
          expect(result.used_2fa_method).to eq(nil)
        end
      end

      context "when method selected is TOTP" do
        let(:method) { UserSecondFactor.methods[:totp] }
        let(:token) { user.user_second_factors.totps.first.totp_object.now }

        context "when totp params are provided" do
          let(:params) { { second_factor_token: token, second_factor_method: method } }

          it "validates totp OK" do
            expect(user.authenticate_second_factor(params, server_session).ok).to eq(true)
          end

          it "sets used_2fa_method to totp" do
            expect(user.authenticate_second_factor(params, server_session).used_2fa_method).to eq(
              UserSecondFactor.methods[:totp],
            )
          end

          context "when the user does not have TOTP enabled" do
            let(:token) { "test" }

            before { user.totps.destroy_all }

            it "returns an error" do
              result = user.authenticate_second_factor(params, server_session)
              expect(result.ok).to eq(false)
              expect(result.error).to eq(I18n.t("login.not_enabled_second_factor_method"))
              expect(result.used_2fa_method).to eq(nil)
            end
          end
        end
      end

      context "when method selected is Security Keys" do
        let(:method) { UserSecondFactor.methods[:security_key] }

        before do
          simulate_localhost_webauthn_challenge
          DiscourseWebauthn.stage_challenge(user, server_session)
        end

        context "when security key params are valid" do
          let(:params) do
            { second_factor_token: valid_security_key_auth_post_data, second_factor_method: method }
          end

          it "returns OK" do
            expect(user.authenticate_second_factor(params, server_session).ok).to eq(true)
          end

          it "sets used_2fa_method to security keys" do
            expect(user.authenticate_second_factor(params, server_session).used_2fa_method).to eq(
              UserSecondFactor.methods[:security_key],
            )
          end

          context "when the user does not have security keys enabled" do
            before { user.security_keys.destroy_all }

            it "returns an error" do
              result = user.authenticate_second_factor(params, server_session)
              expect(result.ok).to eq(false)
              expect(result.error).to eq(I18n.t("login.not_enabled_second_factor_method"))
              expect(result.used_2fa_method).to eq(nil)
            end
          end
        end
      end

      context "when method selected is Backup Codes" do
        let(:method) { UserSecondFactor.methods[:backup_codes] }
        let!(:backup_code) { Fabricate(:user_second_factor_backup, user: user) }

        context "when backup code params are provided" do
          let(:params) do
            { second_factor_token: "iAmValidBackupCode", second_factor_method: method }
          end

          context "when backup codes enabled" do
            it "validates codes OK" do
              expect(user.authenticate_second_factor(params, server_session).ok).to eq(true)
            end

            it "sets used_2fa_method to backup codes" do
              expect(user.authenticate_second_factor(params, server_session).used_2fa_method).to eq(
                UserSecondFactor.methods[:backup_codes],
              )
            end
          end

          context "when backup codes disabled" do
            before { user.user_second_factors.backup_codes.destroy_all }

            it "returns an error" do
              result = user.authenticate_second_factor(params, server_session)
              expect(result.ok).to eq(false)
              expect(result.error).to eq(I18n.t("login.not_enabled_second_factor_method"))
              expect(result.used_2fa_method).to eq(nil)
            end
          end
        end
      end

      context "when no totp params are provided" do
        let(:params) do
          {
            second_factor_token: valid_security_key_auth_post_data,
            second_factor_method: UserSecondFactor.methods[:security_key],
          }
        end

        it "validates the security key OK" do
          expect(user.authenticate_second_factor(params, server_session).ok).to eq(true)
        end

        it "sets used_2fa_method to security keys" do
          expect(user.authenticate_second_factor(params, server_session).used_2fa_method).to eq(
            UserSecondFactor.methods[:security_key],
          )
        end
      end

      context "when totp params are provided" do
        let(:params) do
          {
            second_factor_token: user.user_second_factors.totps.first.totp_object.now,
            second_factor_method: UserSecondFactor.methods[:totp],
          }
        end

        it "validates totp OK" do
          expect(user.authenticate_second_factor(params, server_session).ok).to eq(true)
        end

        it "sets used_2fa_method to totp" do
          expect(user.authenticate_second_factor(params, server_session).used_2fa_method).to eq(
            UserSecondFactor.methods[:totp],
          )
        end
      end
    end
  end

  describe "backup codes" do
    describe "#generate_backup_codes" do
      it "generates and stores 10 backup codes" do
        backup_codes = user.generate_backup_codes

        expect(backup_codes.length).to be 10
        expect(user_backup.user_second_factors.backup_codes).to be_present
        expect(user_backup.user_second_factors.backup_codes.pluck(:method).uniq[0]).to eq(
          UserSecondFactor.methods[:backup_codes],
        )
        expect(user_backup.user_second_factors.backup_codes.pluck(:enabled).uniq[0]).to eq(true)
      end
    end

    describe "#create_backup_codes" do
      it "creates 10 backup-code records" do
        raw_codes = Array.new(10) { SecureRandom.hex(8) }
        backup_codes = another_user.create_backup_codes(raw_codes)

        expect(another_user.user_second_factors.backup_codes.length).to be 10
      end
    end

    describe "#authenticate_backup_code" do
      it "authenticates a backup code once" do
        backup_code = "iAmValidBackupCode"

        expect(user_backup.authenticate_backup_code(backup_code)).to eq(true)
        expect(user_backup.authenticate_backup_code(backup_code)).to eq(false)
      end

      describe "when code is blank" do
        it "rejects the code" do
          expect(user_backup.authenticate_backup_code(nil)).to eq(false)
        end
      end

      describe "when code is invalid" do
        it "rejects the code" do
          expect(user_backup.authenticate_backup_code("notValidBackupCode")).to eq(false)
        end
      end
    end

    describe "#backup_codes_enabled?" do
      describe "when user does not have a second factor backup enabled" do
        it "returns false" do
          expect(another_user.backup_codes_enabled?).to eq(false)
        end
      end

      describe "when user's second factor backup codes have been used" do
        it "returns false" do
          user_backup.user_second_factors.backup_codes.update_all(enabled: false)
          expect(user_backup.backup_codes_enabled?).to eq(false)
        end
      end

      describe "when user's second factor code is available" do
        it "returns true" do
          expect(user_backup.backup_codes_enabled?).to eq(true)
        end
      end

      describe "when SSO is enabled" do
        it "returns false" do
          SiteSetting.discourse_connect_url = "http://someurl.com"
          SiteSetting.discourse_connect_secret = "x" * 10
          SiteSetting.enable_discourse_connect = true

          expect(user_backup.backup_codes_enabled?).to eq(false)
        end
      end

      describe "when local login is disabled" do
        it "returns true when enforce_second_factor_on_external_auth is enabled" do
          SiteSetting.enable_local_logins = false

          expect(user_backup.backup_codes_enabled?).to eq(true)
        end

        it "returns false when enforce_second_factor_on_external_auth is disabled" do
          SiteSetting.enable_local_logins = false
          SiteSetting.enforce_second_factor_on_external_auth = false

          expect(user_backup.backup_codes_enabled?).to eq(false)
        end
      end
    end
  end

  def disable_totp
    user.user_second_factors.totps.first.update!(enabled: false)
  end

  def disable_security_key
    user.security_keys.first.destroy!
  end
end
