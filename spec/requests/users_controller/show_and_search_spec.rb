# frozen_string_literal: true

require "rotp"
require "discourse_ip_info"

RSpec.describe UsersController do
  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:user1) do
    Fabricate(:user, username: "someusername", refresh_auto_groups: true, created_at: 6.minutes.ago)
  end
  fab!(:another_user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:invitee, :user)
  fab!(:inviter, :user)

  fab!(:admin)
  fab!(:moderator)
  fab!(:inactive_user)

  # Unfortunately, there are tests that depend on the user being created too
  # late for fab! to work.
  let(:user_deferred) { Fabricate(:user, refresh_auto_groups: true) }

  before { SiteSetting.hide_email_address_taken = false }

  describe "#topic_tracking_state" do
    context "when anon" do
      it "raises an error on anon for topic_tracking_state" do
        get "/u/#{user1.username}/topic-tracking-state.json"
        expect(response.status).to eq(403)
      end
    end

    context "when logged on" do
      it "detects new topic" do
        sign_in(user1)

        topic = Fabricate(:topic)
        get "/u/#{user1.username}/topic-tracking-state.json"

        expect(response.status).to eq(200)
        states = response.parsed_body
        expect(states[0]["topic_id"]).to eq(topic.id)
      end
    end
  end

  describe "#summary" do
    before do
      user.user_stat.update!(post_count: 1)
      user1.user_stat.update!(post_count: 1)
      user_deferred.user_stat.update!(post_count: 1)
    end

    it "caches separately per automatic translation preference" do
      SiteSetting.content_localization_enabled = true
      SiteSetting.set_locale_from_accept_language_header = true
      topic = Fabricate(:topic, user: user, locale: "en")
      Fabricate(:post, topic: topic, user: user)
      Fabricate(:topic_localization, topic: topic, locale: "ja", fancy_title: "翻訳された題名")

      cookies[ContentLocalization::AUTOMATICALLY_TRANSLATE_COOKIE] = "false"
      get "/u/#{user.username_lower}/summary.json", headers: { "HTTP_ACCEPT_LANGUAGE" => "ja" }
      expect(response.parsed_body["topics"].first["fancy_title"]).to eq(topic.fancy_title)

      cookies[ContentLocalization::AUTOMATICALLY_TRANSLATE_COOKIE] = "true"
      get "/u/#{user.username_lower}/summary.json", headers: { "HTTP_ACCEPT_LANGUAGE" => "ja" }
      expect(response.parsed_body["topics"].first["fancy_title"]).to eq("翻訳された題名")
    end

    it "generates summary info" do
      create_post(user: user)

      get "/u/#{user.username_lower}/summary.json"
      expect(response.headers["X-Robots-Tag"]).to eq("noindex")
      expect(response.status).to eq(200)
      json = response.parsed_body

      expect(json["user_summary"]["topic_count"]).to eq(1)
      expect(json["user_summary"]["post_count"]).to eq(1)
    end

    context "when user has hidden posts with links" do
      fab!(:user) { Fabricate(:user, trust_level: 4) }
      fab!(:topic) { Fabricate(:topic, user:) }
      fab!(:visible_post) do
        create_post(topic:, user:, raw: "Check out [this link](https://visible-link.com)")
      end
      fab!(:another_visible_post) do
        create_post(topic:, user:, raw: "And [another link](https://another-visible-link.com)")
      end
      fab!(:hidden_post) do
        create_post(topic:, user:, raw: "This has a [hidden link](https://hidden-link.com)")
      end
      fab!(:deleted_post) do
        create_post(topic:, user:, raw: "This has a [deleted link](https://deleted-link.com)")
      end

      before do
        deleted_post.trash!
        hidden_post.hide!(PostActionType.types[:off_topic])
        sign_in(user)
      end

      it "doesn't include links from hidden or deleted posts" do
        get "/u/#{user.username}/summary.json"

        expect(response.status).to eq(200)

        links = response.parsed_body["user_summary"]["links"]

        expect(links.map { it["url"] }).to contain_exactly(
          "https://visible-link.com",
          "https://another-visible-link.com",
        )
      end
    end

    context "when `hide_user_profiles_from_public` site setting is enabled" do
      before { SiteSetting.hide_user_profiles_from_public = true }

      it "returns 200 for logged in users" do
        sign_in(Fabricate(:user))

        get "/u/#{user.username_lower}/summary.json"

        expect(response.status).to eq(200)
      end

      it "returns 403 for anonymous users" do
        get "/u/#{user.username_lower}/summary.json"

        expect(response.status).to eq(403)
      end
    end

    context "when `hide_profile` user option is checked" do
      before_all { user1.user_option.update_columns(hide_profile: true) }

      it "returns 404" do
        get "/u/#{user1.username_lower}/summary.json"
        expect(response.status).to eq(404)
      end

      it "returns summary info if `allow_users_to_hide_profile` is false" do
        SiteSetting.allow_users_to_hide_profile = false

        get "/u/#{user1.username_lower}/summary.json"
        expect(response.status).to eq(200)
      end
    end

    context "with avatar flair in Most... sections" do
      it "returns data for automatic groups flair" do
        liker = Fabricate(:user, admin: true, moderator: true, trust_level: 1)
        create_and_like_post(user_deferred, liker)

        get "/u/#{user_deferred.username_lower}/summary.json"
        json = response.parsed_body

        expect(json["user_summary"]["most_liked_by_users"][0]["admin"]).to eq(true)
        expect(json["user_summary"]["most_liked_by_users"][0]["moderator"]).to eq(true)
        expect(json["user_summary"]["most_liked_by_users"][0]["trust_level"]).to eq(1)
      end

      it "returns data for flair when an icon is used" do
        group =
          Fabricate(
            :group,
            name: "Groupie",
            flair_bg_color: "111111",
            flair_color: "999999",
            flair_icon: "icon",
          )
        liker = Fabricate(:user, flair_group: group, refresh_auto_groups: true)
        create_and_like_post(user_deferred, liker)

        get "/u/#{user_deferred.username_lower}/summary.json"
        json = response.parsed_body

        expect(json["user_summary"]["most_liked_by_users"][0]["flair_name"]).to eq("Groupie")
        expect(json["user_summary"]["most_liked_by_users"][0]["flair_url"]).to eq("icon")
        expect(json["user_summary"]["most_liked_by_users"][0]["flair_bg_color"]).to eq("111111")
        expect(json["user_summary"]["most_liked_by_users"][0]["flair_color"]).to eq("999999")
      end

      it "returns data for flair when an image is used" do
        upload = Fabricate(:upload)
        group = Fabricate(:group, name: "Groupie", flair_bg_color: "111111", flair_upload: upload)
        liker = Fabricate(:user, flair_group: group)
        create_and_like_post(user_deferred, liker)

        get "/u/#{user_deferred.username_lower}/summary.json"
        json = response.parsed_body

        expect(json["user_summary"]["most_liked_by_users"][0]["flair_name"]).to eq("Groupie")
        expect(json["user_summary"]["most_liked_by_users"][0]["flair_url"]).to eq(upload.url)
        expect(json["user_summary"]["most_liked_by_users"][0]["flair_bg_color"]).to eq("111111")
      end

      def create_and_like_post(likee, liker)
        UserActionManager.enable
        post = create_post(user: likee)
        PostActionCreator.like(liker, post)
      end
    end

    it "returns localized category names in summary for the reader's locale" do
      SiteSetting.content_localization_enabled = true
      owner = Fabricate(:user, locale: "en")
      japanese_reader = Fabricate(:user, locale: "ja")
      english_reader = Fabricate(:user, locale: "en")
      category = Fabricate(:category, locale: "en")
      localization = CategoryLocalization.create!(category:, locale: "ja", name: "日本語名")
      topic = Fabricate(:topic, category:, user: owner)
      Fabricate(:post, topic:, user: owner)
      owner.user_stat.update!(post_count: 1)

      sign_in(japanese_reader)
      get "/u/#{owner.username}/summary.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["user_summary"]["top_categories"][0]["name"]).to eq(
        localization.name,
      )

      sign_in(english_reader)
      get "/u/#{owner.username}/summary.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["user_summary"]["top_categories"][0]["name"]).to eq(category.name)
    end

    context "when content localization enabled" do
      fab!(:topic) { Fabricate(:topic, user:, locale: "en") }
      fab!(:es_localization) { Fabricate(:topic_localization, topic:, locale: "es") }
      fab!(:de_localization) { Fabricate(:topic_localization, topic:, locale: "de") }

      before do
        SiteSetting.content_localization_enabled = true
        SiteSetting.content_localization_supported_locales = "es|de"
      end

      it "returns localized topic titles in summary" do
        I18n.stubs(:locale).returns(:es)
        get "/u/#{user.username_lower}/summary.json"
        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["topics"][0]["fancy_title"]).to eq(es_localization.fancy_title)

        I18n.stubs(:locale).returns(:de)
        get "/u/#{user.username_lower}/summary.json"
        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["topics"][0]["fancy_title"]).to eq(de_localization.fancy_title)
      end
    end
  end

  describe "#confirm_admin" do
    it "fails without a valid token" do
      get "/u/confirm-admin/invalid-token.json"
      expect(response).not_to be_successful
    end

    it "fails with a missing token" do
      get "/u/confirm-admin/a0a0a0a0a0.json"
      expect(response).to_not be_successful
    end

    it "succeeds with a valid code as anonymous" do
      ac = AdminConfirmation.new(user1, admin)
      ac.create_confirmation
      get "/u/confirm-admin/#{ac.token}.json"
      expect(response.status).to eq(200)

      user1.reload
      expect(user1.admin?).to eq(false)
    end

    it "succeeds with a valid code when logged in as that user" do
      sign_in(admin)

      ac = AdminConfirmation.new(user1, admin)
      ac.create_confirmation
      get "/u/confirm-admin/#{ac.token}.json", params: { token: ac.token }
      expect(response.status).to eq(200)

      user1.reload
      expect(user1.admin?).to eq(false)
    end

    it "fails if you're logged in as a different account" do
      sign_in(admin)

      ac = AdminConfirmation.new(user1, Fabricate(:admin))
      ac.create_confirmation
      get "/u/confirm-admin/#{ac.token}.json"
      expect(response).to_not be_successful

      user1.reload
      expect(user1.admin?).to eq(false)
    end

    describe "post" do
      it "gives the user admin access when POSTed" do
        ac = AdminConfirmation.new(user1, admin)
        ac.create_confirmation
        post "/u/confirm-admin/#{ac.token}.json"
        expect(response.status).to eq(200)

        user1.reload
        expect(user1.admin?).to eq(true)
      end
    end
  end

  describe "#update_activation_email" do
    before do
      UsersController.any_instance.stubs(:honeypot_value).returns(nil)
      UsersController.any_instance.stubs(:challenge_value).returns(nil)
    end

    let(:post_user) do
      post "/u.json",
           params: {
             username: "osamatest",
             password: "strongpassword",
             email: "osama@example.com",
           }
      user = User.where(username: "osamatest").first
      user.active = false
      user.save!
      user
    end

    context "when the account has redeemed an invite" do
      fab!(:inviter) { Fabricate(:user, trust_level: TrustLevel[2]) }

      before { SiteSetting.enable_local_logins_via_email = false }

      def redeem_invite(invite, email: "invitee@example.com")
        put "/invites/show/#{invite.invite_key}.json",
            params: {
              email: email,
              username: "invitee",
              password: "verystrongpassword",
            }
        expect(response.status).to eq(200)
        User.find_by!(username: "invitee")
      end

      def update_invitee_email(user, email)
        put "/u/update-activation-email.json",
            params: {
              username: user.username,
              password: "verystrongpassword",
              email: email,
            }
      end

      it "rejects a change after an unrestricted invite and preserves activation at the original address" do
        invite = Invite.generate(inviter, max_redemptions_allowed: 5)
        user = redeem_invite(invite)
        original_email = user.email
        original_token = user.email_tokens.find_by!(scope: EmailToken.scopes[:signup])
        signup_email =
          Jobs::CriticalUserEmail
            .jobs
            .reverse
            .map { |job| job["args"].first }
            .find { |args| args["user_id"] == user.id && args["type"] == "signup" }

        update_invitee_email(user, "changed@example.net")

        expect(response.status).to eq(403)
        expect(response.parsed_body["errors"]).to contain_exactly(
          I18n.t("activation.email_change_not_allowed_after_invite"),
        )
        expect(user.reload.email).to eq(original_email)
        expect(user.email_tokens.where(email: "changed@example.net")).to be_empty
        expect(EmailToken.exists?(original_token.id)).to eq(true)

        put "/u/activate-account/#{signup_email["email_token"]}.json"

        expect(response.status).to eq(200)
        expect(user.reload).to be_active
      end

      it "rejects a change when the redeemed account already has private message access" do
        invite = Invite.generate(inviter, max_redemptions_allowed: 5)
        user = redeem_invite(invite)
        pm = Fabricate(:private_message_topic, user: inviter, recipient: user)
        expect(pm.allowed_users).to include(user)

        update_invitee_email(user, "changed@example.net")

        expect(response.status).to eq(403)
        expect(user.reload.email).to eq("invitee@example.com")
        expect(user).not_to be_active
        expect(user.email_tokens.where(email: "changed@example.net")).to be_empty
      end

      it "rejects a same-domain typo correction after a group invite" do
        group = Fabricate(:group)
        invite = Invite.generate(admin, domain: "example.com", group_ids: [group.id])
        user = redeem_invite(invite, email: "invtee@example.com")
        expect(user.groups).to include(group)

        update_invitee_email(user, "invitee@example.com")

        expect(response.status).to eq(403)
        expect(user.reload.email).to eq("invtee@example.com")
      end

      it "rejects a change after an email-specific invite" do
        invite = Invite.generate(inviter, email: "invitee@example.com", skip_email: true)
        user = redeem_invite(invite)

        update_invitee_email(user, "changed@example.net")

        expect(response.status).to eq(403)
        expect(user.reload.email).to eq("invitee@example.com")
      end

      it "rejects a change after the redeemed invite was soft-deleted" do
        invite = Invite.generate(inviter, max_redemptions_allowed: 5)
        user = redeem_invite(invite)
        invite.trash!(inviter)

        update_invitee_email(user, "changed@example.net")

        expect(response.status).to eq(403)
        expect(user.reload.email).to eq("invitee@example.com")
      end

      it "rejects a change after the redeemed invite was hard-deleted" do
        invite = Invite.generate(inviter, max_redemptions_allowed: 5)
        user = redeem_invite(invite)
        invite.destroy!

        update_invitee_email(user, "changed@example.net")

        expect(response.status).to eq(403)
        expect(user.reload.email).to eq("invitee@example.com")
      end

      it "allows resending activation to the unchanged address after normalization" do
        invite = Invite.generate(inviter, max_redemptions_allowed: 5)
        user = redeem_invite(invite)

        update_invitee_email(user, " INVITEE@example.com ")

        expect(response.status).to eq(200)
        expect(user.reload.email).to eq("invitee@example.com")
        expect(user.email_tokens.where(email: user.email, expired: false)).to be_present
      end

      it "rejects a change authenticated through the signup session after an invite was redeemed" do
        user = post_user
        Fabricate(:invited_user, user: user)

        put "/u/update-activation-email.json", params: { email: "changed@example.net" }

        expect(response.status).to eq(403)
        expect(user.reload.email).to eq("osama@example.com")
      end
    end

    context "with a session variable" do
      it "raises an error with an invalid session value" do
        post_user

        post "/u.json",
             params: {
               username: "osamatest2",
               password: "strongpassword2",
               email: "osama22@example.com",
             }
        user = User.where(username: "osamatest2").first
        user.destroy

        put "/u/update-activation-email.json", params: { email: "osamaupdated@example.com" }

        expect(response.status).to eq(403)
      end

      it "raises an error for an active user" do
        user = post_user
        user.update(active: true)
        user.save!

        put "/u/update-activation-email.json", params: { email: "osama@example.com" }

        expect(response.status).to eq(403)
      end

      it "rejects an email change when email login activates the user before the lock is acquired" do
        user = post_user
        email = user.email
        activation_pending = true
        allow_any_instance_of(User).to receive(:lock!).and_wrap_original do |lock, *args|
          if activation_pending
            activation_pending = false
            user.activate(invalidate_unverified_password: true)
          end
          lock.call(*args)
        end

        put "/u/update-activation-email.json", params: { email: "attacker@example.com" }

        expect(response.status).to eq(403)
        expect(user.reload.email).to eq(email)
        expect(user.email_tokens.where(email: "attacker@example.com")).not_to exist
      end

      it "raises an error for an account that has been active before" do
        user = post_user
        user.update!(last_seen_at: 1.year.ago)

        put "/u/update-activation-email.json", params: { email: "updatedemail@example.com" }

        expect(response.status).to eq(403)
        expect(response.parsed_body["errors"]).to contain_exactly(
          I18n.t("activation.email_change_not_allowed"),
        )
        expect(user.reload.email).to eq("osama@example.com")
      end

      it "raises an error when logged in" do
        post_user
        sign_in(moderator)

        put "/u/update-activation-email.json", params: { email: "updatedemail@example.com" }

        expect(response.status).to eq(403)
      end

      it "raises an error when the new email is taken" do
        active_user = Fabricate(:user)
        post_user

        put "/u/update-activation-email.json", params: { email: active_user.email }

        expect(response.status).to eq(422)
      end

      it "raises an error when the email is blocklisted" do
        post_user
        SiteSetting.blocked_email_domains = "example.com"
        put "/u/update-activation-email.json", params: { email: "test@example.com" }
        expect(response.status).to eq(422)
      end

      it "can be updated" do
        user = post_user
        token = user.email_tokens.first

        put "/u/update-activation-email.json", params: { email: "updatedemail@example.com" }

        expect(response.status).to eq(200)

        user.reload
        expect(user.email).to eq("updatedemail@example.com")
        expect(
          user.email_tokens.where(email: "updatedemail@example.com", expired: false),
        ).to be_present

        expect(EmailToken.find_by(id: token.id)).to eq(nil)
      end

      it "tells the user to slow down after many requests" do
        RateLimiter.enable
        freeze_time

        post_user

        6.times do |n|
          put "/u/update-activation-email.json",
              params: {
                email: "updatedemail#{n}@example.com",
              },
              env: {
                REMOTE_ADDR: "1.2.3.#{n}",
              }
        end

        expect(response.status).to eq(429)
      end
    end

    context "with a username and password" do
      it "raises an error with an invalid username" do
        put "/u/update-activation-email.json",
            params: {
              username: "eviltrout",
              password: "invalid-password",
              email: "updatedemail@example.com",
            }

        expect(response.status).to eq(403)
      end

      it "rejects a password that changes before the lock is acquired" do
        user = inactive_user
        email = user.email
        allow_any_instance_of(User).to receive(:lock!).and_wrap_original do |lock, *args|
          user.password = "replacementpassword"
          user.save!
          lock.call(*args)
        end

        put "/u/update-activation-email.json",
            params: {
              username: user.username,
              password: "qwerqwer123",
              email: "attacker@example.com",
            }

        expect(response.status).to eq(403)
        expect(user.reload.email).to eq(email)
        expect(user.email_tokens.where(email: "attacker@example.com")).not_to exist
      end

      it "raises an error with an invalid password" do
        put "/u/update-activation-email.json",
            params: {
              username: inactive_user.username,
              password: "invalid-password",
              email: "updatedemail@example.com",
            }

        expect(response.status).to eq(403)
      end

      it "raises an error for an active user" do
        put "/u/update-activation-email.json",
            params: {
              username: Fabricate(:walter_white).username,
              password: "letscook",
              email: "updatedemail@example.com",
            }

        expect(response.status).to eq(403)
      end

      it "raises an error for an admin deactivated for inactivity" do
        admin = Fabricate(:admin, password: "dormantadminpassword", last_seen_at: 2.years.ago)
        Jobs::InvalidateInactiveAdmins.new.execute({})

        put "/u/update-activation-email.json",
            params: {
              username: admin.username,
              password: "dormantadminpassword",
              email: "updatedemail@example.com",
            }

        expect(response.status).to eq(403)
        expect(response.parsed_body["errors"]).to contain_exactly(
          I18n.t("activation.email_change_not_allowed"),
        )
        expect(admin.reload.active).to eq(false)
        expect(admin.email).not_to eq("updatedemail@example.com")
      end

      it "raises an error for an account deactivated by staff before it was ever seen" do
        unseen_user = Fabricate(:user, active: false, password: "qwerqwer123")
        Fabricate(
          :user_history,
          acting_user: admin,
          target_user_id: unseen_user.id,
          action: UserHistory.actions[:deactivate_user],
        )

        put "/u/update-activation-email.json",
            params: {
              username: unseen_user.username,
              password: "qwerqwer123",
              email: "updatedemail@example.com",
            }

        expect(response.status).to eq(403)
        expect(response.parsed_body["errors"]).to contain_exactly(
          I18n.t("activation.email_change_not_allowed"),
        )
        expect(unseen_user.reload.active).to eq(false)
        expect(unseen_user.email).not_to eq("updatedemail@example.com")
      end

      it "raises an error when logged in" do
        sign_in(moderator)

        put "/u/update-activation-email.json",
            params: {
              username: inactive_user.username,
              password: "qwerqwer123",
              email: "updatedemail@example.com",
            }

        expect(response.status).to eq(403)
      end

      it "raises an error when the new email is taken" do
        put "/u/update-activation-email.json",
            params: {
              username: inactive_user.username,
              password: "qwerqwer123",
              email: user.email,
            }

        expect(response.status).to eq(422)
      end

      it "can be updated" do
        user = inactive_user
        token = user.email_tokens.first

        put "/u/update-activation-email.json",
            params: {
              username: user.username,
              password: "qwerqwer123",
              email: "updatedemail@example.com",
            }

        expect(response.status).to eq(200)

        user.reload
        expect(user.email).to eq("updatedemail@example.com")
        expect(
          user.email_tokens.where(email: "updatedemail@example.com", expired: false),
        ).to be_present

        expect(EmailToken.find_by(id: token.id)).to eq(nil)
      end

      context "when the user is approved" do
        let(:approved_user) do
          Fabricate(
            :user,
            active: false,
            approved: true,
            approved_by: admin,
            approved_at: 1.day.ago,
            password: "qwerqwer123",
          )
        end

        before { SiteSetting.must_approve_users = true }

        it "preserves approval when correcting an unconfirmed email" do
          put "/u/update-activation-email.json",
              params: {
                username: approved_user.username,
                password: "qwerqwer123",
                email: "updatedemail@example.com",
              }

          expect(response.status).to eq(200)
          expect(approved_user.reload).to be_approved
        end

        it "revokes approval when changing a confirmed email" do
          approved_user.email_tokens.find_by(email: approved_user.email).update!(confirmed: true)

          put "/u/update-activation-email.json",
              params: {
                username: approved_user.username,
                password: "qwerqwer123",
                email: "updatedemail@example.com",
              }

          expect(response.status).to eq(200)

          approved_user.reload
          expect(approved_user).not_to be_approved
          expect(approved_user.approved_by).to be_nil
          expect(approved_user.approved_at).to be_nil
        end

        context "when approval came from an auto-approved email domain" do
          before { SiteSetting.auto_approve_email_domains = "example.com" }

          def sign_up(email)
            post "/u.json",
                 params: {
                   username: "domainuser",
                   password: "strongpassword1",
                   email: email,
                 }
            expect(response.status).to eq(200)

            User.find_by(username: "domainuser").tap { |user| expect(user).to be_approved }
          end

          def change_activation_email(email)
            put "/u/update-activation-email.json",
                params: {
                  username: "domainuser",
                  password: "strongpassword1",
                  email: email,
                }
            expect(response.status).to eq(200)
          end

          it "requires staff approval after moving to a domain that does not qualify" do
            user = sign_up("someone@example.com")

            change_activation_email("someone@other.com")

            raw_token =
              Jobs::CriticalUserEmail
                .jobs
                .map { |job| job["args"].first }
                .find { |args| args["to_address"] == "someone@other.com" }[
                "email_token"
              ]

            put "/u/activate-account/#{raw_token}.json"

            user.reload
            expect(user).to be_active
            expect(user).not_to be_approved
            expect(response.parsed_body["needs_approval"]).to eq(true)
            expect(session[:current_user_id]).to be_blank
          end

          it "preserves approval given by staff when moving to a domain that does not qualify" do
            user = sign_up("someone@example.com")
            user.update!(approved_by: admin)

            change_activation_email("someone@other.com")

            expect(user.reload).to be_approved
          end

          it "requires staff approval when the domain stopped qualifying before the move" do
            user = sign_up("someone@example.com")
            SiteSetting.auto_approve_email_domains = "another.com"

            change_activation_email("someone@other.com")

            expect(user.reload).not_to be_approved
          end

          it "preserves approval when correcting the email within a qualifying domain" do
            user = sign_up("someone@example.com")

            change_activation_email(" Corrected@Example.com ")

            user.reload
            expect(user.email).to eq("corrected@example.com")
            expect(user).to be_approved
          end
        end
      end

      it "tells the user to slow down after many requests" do
        RateLimiter.enable
        freeze_time

        inactive_user

        6.times do |n|
          put "/u/update-activation-email.json",
              params: {
                username: user.username,
                password: "qwerqwer123",
                email: "updatedemail#{n}@example.com",
              },
              env: {
                REMOTE_ADDR: "1.2.3.#{n}",
              }
        end

        expect(response.status).to eq(429)
      end
    end
  end

  describe "#show" do
    context "when anon" do
      let(:user) { Discourse.system_user }

      it "returns success" do
        get "/u/#{user.username}.json"
        expect(response.status).to eq(200)
        parsed = response.parsed_body["user"]

        expect(parsed["username"]).to eq(user.username)
        expect(parsed["profile_hidden"]).to be_blank
        expect(parsed["trust_level"]).to be_present
        expect(response.headers["X-Robots-Tag"]).to eq("noindex")
      end

      it "returns a hidden profile" do
        user.user_option.update_column(:hide_profile, true)

        get "/u/#{user.username}.json"
        expect(response.status).to eq(200)
        parsed = response.parsed_body["user"]

        expect(parsed["username"]).to eq(user.username)
        expect(parsed["profile_hidden"]).to eq(true)
        expect(parsed["trust_level"]).to be_blank
        expect(response.headers["X-Robots-Tag"]).to eq("noindex")
      end

      it "returns 403 to anonymous users when profiles are hidden" do
        SiteSetting.hide_user_profiles_from_public = true
        get "/u/#{user.username}.json"
        expect(response.headers["X-Robots-Tag"]).to eq("noindex")
        expect(response).to have_http_status(:forbidden)
        get "/u/#{user.username}/messages.json"
        expect(response).to have_http_status(:forbidden)
      end

      it "returns 403 to crawlers when profiles are hidden" do
        SiteSetting.hide_user_profiles_from_public = true
        get "/u/#{user.username}", headers: { "User-Agent" => "Googlebot" }
        expect(response).to have_http_status(:forbidden)
        expect(response.body).to have_tag("body.crawler")
        expect(response.headers["X-Robots-Tag"]).to eq("noindex")
      end

      it "does not leak retained custom avatar and gravatar images to anonymous viewers" do
        another_user.user_stat.update!(post_count: 1)
        custom_upload = Fabricate(:upload, user: another_user)
        gravatar_upload = Fabricate(:upload, user: another_user)
        another_user.create_user_avatar!(
          custom_upload_id: custom_upload.id,
          gravatar_upload_id: gravatar_upload.id,
        )

        get "/u/#{another_user.username}.json"
        expect(response.status).to eq(200)
        parsed = response.parsed_body["user"]

        expect(parsed).not_to have_key("custom_avatar_upload_id")
        expect(parsed).not_to have_key("custom_avatar_template")
        expect(parsed).not_to have_key("gravatar_avatar_upload_id")
        expect(parsed).not_to have_key("gravatar_avatar_template")
      end

      describe "user profile views" do
        it "tracks an anonymous profile view" do
          get "/"
          UserProfileView.expects(:add).with(another_user.user_profile.id, request.remote_ip, nil)
          get "/u/#{another_user.username}.json"
        end

        it "skips tracking" do
          UserProfileView.expects(:add).never
          get "/u/#{user.username}.json", params: { skip_track_visit: true }
        end
      end
    end

    context "when logged in" do
      before { sign_in(user1) }

      it "returns success" do
        get "/u/#{user1.username}.json"
        expect(response.status).to eq(200)
        expect(response.headers["X-Robots-Tag"]).to eq("noindex")

        json = response.parsed_body

        expect(json["user"]["has_title_badges"]).to eq(false)
      end

      it "exposes the owner's retained custom avatar and gravatar metadata" do
        custom_upload = Fabricate(:upload, user: user1)
        gravatar_upload = Fabricate(:upload, user: user1)
        user1.create_user_avatar!(
          custom_upload_id: custom_upload.id,
          gravatar_upload_id: gravatar_upload.id,
        )

        get "/u/#{user1.username}.json"
        expect(response.status).to eq(200)
        parsed = response.parsed_body["user"]

        expect(parsed["custom_avatar_upload_id"]).to eq(custom_upload.id)
        expect(parsed["custom_avatar_template"]).to eq(
          User.avatar_template(user1.username, custom_upload.id),
        )
        expect(parsed["gravatar_avatar_upload_id"]).to eq(gravatar_upload.id)
        expect(parsed["gravatar_avatar_template"]).to eq(
          User.avatar_template(user1.username, gravatar_upload.id),
        )
      end

      it "returns not found when the username doesn't exist" do
        get "/u/madeuppity.json"
        expect(response).not_to be_successful
        expect(response.headers["X-Robots-Tag"]).to eq("noindex")
      end

      it "returns not found when the user is inactive" do
        inactive = Fabricate(:user, active: false)
        get "/u/#{inactive.username}.json"
        expect(response).not_to be_successful
        expect(response.headers["X-Robots-Tag"]).to eq("noindex")
      end

      it "returns success when show_inactive_accounts is true and user is logged in" do
        SiteSetting.show_inactive_accounts = true
        inactive = Fabricate(:user, active: false)
        get "/u/#{inactive.username}.json"
        expect(response.status).to eq(200)
      end

      it "raises an error on invalid access" do
        Guardian.any_instance.expects(:can_see?).with(user1).returns(false)
        get "/u/#{user1.username}.json"
        expect(response).to be_forbidden
        expect(response.headers["X-Robots-Tag"]).to eq("noindex")
      end

      describe "user profile views" do
        it "tracks a signed-in user's profile view" do
          UserProfileView.expects(:add).with(
            another_user.user_profile.id,
            request.remote_ip,
            user1.id,
          )
          get "/u/#{another_user.username}.json"
        end

        it "does not track a user viewing their own profile" do
          UserProfileView.expects(:add).never
          get "/u/#{user1.username}.json"
        end

        it "skips tracking" do
          UserProfileView.expects(:add).never
          get "/u/#{user1.username}.json", params: { skip_track_visit: true }
        end
      end

      context "when fetching a user by external_id" do
        before { user1.create_single_sign_on_record(external_id: "997", last_payload: "") }

        it "returns fetch for a matching external_id" do
          get "/u/by-external/997.json"
          expect(response.status).to eq(200)
          expect(response.parsed_body["user"]["username"]).to eq(user1.username)
        end

        it "returns not found when external_id doesn't match" do
          get "/u/by-external/99.json"
          expect(response).not_to be_successful
        end

        context "for an external provider" do
          before do
            sign_in(admin)
            enable_auth_provider(:google_oauth2)
            UserAssociatedAccount.create!(
              user: user1,
              provider_uid: "myuid",
              provider_name: "google_oauth2",
            )
          end

          it "doesn't work for non-admin" do
            sign_in(user1)
            get "/u/by-external/google_oauth2/myuid.json"
            expect(response.status).to eq(403)
          end

          it "can fetch the user" do
            get "/u/by-external/google_oauth2/myuid.json"
            expect(response.status).to eq(200)
            expect(response.parsed_body["user"]["username"]).to eq(user1.username)
          end

          it "fails for disabled provider" do
            SiteSetting.enable_google_oauth2_logins = false
            get "/u/by-external/google_oauth2/myuid.json"
            expect(response.status).to eq(404)
          end

          it "returns 404 for missing user" do
            get "/u/by-external/google_oauth2/myotheruid.json"
            expect(response.status).to eq(404)
          end
        end
      end

      describe "include_post_count_for" do
        fab!(:topic)

        before_all do
          Fabricate(:post, user: user1, topic: topic)
          Fabricate(:post, user: admin, topic: topic)
          Fabricate(:post, user: admin, topic: topic, post_type: Post.types[:whisper])
        end

        it "excludes hidden posts from another viewer's topic post count" do
          Fabricate(:post, user: admin, topic: topic, hidden: true)
          get "/u/#{admin.username}.json", params: { include_post_count_for: topic.id }
          expect(response.status).to eq(200)
          expect(response.parsed_body.dig("user", "topic_post_count", topic.id.to_s)).to eq(1)

          sign_in(admin)
          get "/u/#{admin.username}.json", params: { include_post_count_for: topic.id }
          expect(response.parsed_body.dig("user", "topic_post_count", topic.id.to_s)).to eq(3)
        end

        it "includes only visible posts" do
          get "/u/#{admin.username}.json", params: { include_post_count_for: topic.id }
          topic_post_count = response.parsed_body.dig("user", "topic_post_count")
          expect(topic_post_count[topic.id.to_s]).to eq(1)
        end

        it "doesn't include the post count when the signed in user doesn't have access" do
          c = Fabricate(:category, read_restricted: true)
          topic.update(category_id: c.id)
          expect(Guardian.new(user1).can_see?(topic)).to eq(false)
          get "/u/#{admin.username}.json", params: { include_post_count_for: topic.id }
          topic_post_count = response.parsed_body.dig("user", "topic_post_count")
          expect(topic_post_count).to eq(nil)
        end

        it "includes all post types for staff members" do
          SiteSetting.whispers_allowed_groups = "#{Group::AUTO_GROUPS[:staff]}"
          sign_in(admin)

          get "/u/#{admin.username}.json", params: { include_post_count_for: topic.id }
          topic_post_count = response.parsed_body.dig("user", "topic_post_count")
          expect(topic_post_count[topic.id.to_s]).to eq(2)
        end
      end
    end

    it "returns the user" do
      get "/u/#{user1.username}"

      expect(response.status).to eq(200)
      expect(response.body).to include(user1.username)
    end

    it "does not return a private user profile" do
      user1.user_profile.update!(bio_raw: "Hello world!")
      user1.user_option.update!(hide_profile: true)

      get "/u/#{user1.username}"

      expect(response.status).to eq(200)
      expect(response.body).not_to include("Hello world!")
    end

    describe "when username contains a period" do
      before_all { user1.update!(username: "test.test") }

      it "returns the user" do
        get "/u/#{user1.username}"

        expect(response.status).to eq(200)
        expect(response.body).to include(user1.username)
      end
    end

    describe "auth token IP visibility" do
      before { DiscourseIpInfo.open_db(Rails.root.join("spec/fixtures/mmdb").to_s) }

      let!(:token) do
        UserAuthToken.generate!(
          user_id: user1.id,
          client_ip: "81.2.69.142",
          user_agent: "Mozilla/5.0",
        )
      end

      it "omits client_ip but keeps location when a moderator without can_see_ip views another user" do
        SiteSetting.moderators_view_ips = false
        sign_in(moderator)

        get "/u/#{user1.username}.json"

        expect(response.status).to eq(200)
        serialized_token = response.parsed_body.dig("user", "user_auth_tokens", 0)
        expect(serialized_token.keys).not_to include("client_ip")
        expect(serialized_token["location"]).to eq("London, England, United Kingdom")
        expect(response.body).not_to include(token.client_ip.to_s)
      end

      it "includes client_ip when an admin views another user" do
        sign_in(admin)

        get "/u/#{user1.username}.json"

        expect(response.status).to eq(200)
        serialized_token = response.parsed_body.dig("user", "user_auth_tokens", 0)
        expect(serialized_token["client_ip"]).to eq(token.client_ip.to_s)
      end

      it "includes client_ip when a user views their own tokens" do
        SiteSetting.moderators_view_ips = false
        sign_in(user1)

        get "/u/#{user1.username}.json"

        expect(response.status).to eq(200)
        auth_tokens = response.parsed_body.dig("user", "user_auth_tokens")
        serialized_token = auth_tokens.find { |auth_token| auth_token["id"] == token.id }
        expect(serialized_token["client_ip"]).to eq(token.client_ip.to_s)
      end
    end
  end

  describe "anonymous account penalty privacy" do
    it "keeps shared penalty expiry dates private on public cards and profiles" do
      freeze_time
      SiteSetting.allow_anonymous_mode = true
      SiteSetting.anonymous_posting_allowed_groups = Group::AUTO_GROUPS[:trust_level_1].to_s
      member = Fabricate(:user, trust_level: 1)
      shadow = AnonymousShadowCreator.get(member)
      member.user_stat.update!(post_count: 1)
      shadow.user_stat.update!(post_count: 1)
      expiry = 3.days.from_now

      UserSilencer.new(member, admin, keep_posts: true, silenced_till: expiry).silence
      UserSuspender.new(member, suspended_till: expiry, reason: "spam", by_user: admin).suspend

      ["/u/#{member.username}/card.json", "/u/#{member.username}.json"].each do |path|
        get path
        expect(response.status).to eq(200)
        expect(response.parsed_body["user"]).to include(
          "silenced_till" => expiry.iso8601(3),
          "suspended_till" => expiry.iso8601(3),
        )
      end

      ["/u/#{shadow.username}/card.json", "/u/#{shadow.username}.json"].each do |path|
        get path
        expect(response.status).to eq(200)
        expect(response.parsed_body["user"]).not_to have_key("silenced_till")
        expect(response.parsed_body["user"]).not_to have_key("suspended_till")
      end

      get "/user-cards.json", params: { user_ids: "#{member.id},#{shadow.id}" }
      expect(response.status).to eq(200)
      shadow_card = response.parsed_body["users"].find { |card| card["id"] == shadow.id }
      expect(shadow_card).not_to have_key("silenced_till")
      expect(shadow_card).not_to have_key("suspended_till")

      SiteSetting.allow_anonymous_mode = false
      get "/u/#{shadow.username}/card.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["user"]).not_to have_key("suspended_till")

      SiteSetting.allow_anonymous_mode = true
      sign_in(admin)
      get "/u/#{shadow.username}/card.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["user"]).to include(
        "silenced_till" => expiry.iso8601(3),
        "suspended_till" => expiry.iso8601(3),
      )
    end
  end

  describe "#show_card" do
    context "when anon" do
      let(:user) { Discourse.system_user }

      it "returns success" do
        get "/u/#{user.username}/card.json"
        expect(response.status).to eq(200)
        parsed = response.parsed_body["user"]

        expect(parsed["username"]).to eq(user.username)
        expect(parsed["profile_hidden"]).to be_blank
        expect(parsed["trust_level"]).to be_present
      end

      it "sanitizes suspension and silencing reasons" do
        SiteSetting.hide_suspension_reasons = false
        SiteSetting.hide_silencing_reasons = false
        payload = "public <img src=x onerror=alert(1)> reason"
        penalized_user = Fabricate(:user)
        penalized_user.user_stat.update!(post_count: 1)

        UserSuspender.new(
          penalized_user,
          suspended_till: 2.days.from_now,
          reason: payload,
          by_user: admin,
        ).suspend
        UserSilencer.new(
          penalized_user,
          admin,
          keep_posts: true,
          reason: payload,
          silenced_till: 2.days.from_now,
        ).silence

        get "/u/#{penalized_user.username}/card.json"

        expect(response.status).to eq(200)
        user_json = response.parsed_body["user"]
        expect(user_json["suspend_reason"]).to eq("public  reason")
        expect(user_json["silence_reason"]).to eq("public  reason")
      end

      it "returns 403 to anonymous users when profiles are hidden" do
        SiteSetting.hide_user_profiles_from_public = true
        get "/u/#{user.username}/card.json"
        expect(response).to have_http_status(:forbidden)
      end
    end

    context "when logged in" do
      before { sign_in(user1) }

      it "works correctly" do
        get "/u/#{user.username}/card.json"
        expect(response.status).to eq(200)

        json = response.parsed_body

        expect(json["user"]["associated_accounts"]).to eq(nil) # Not serialized in card
        expect(json["user"]["username"]).to eq(user.username)
      end

      it "returns not found when the username doesn't exist" do
        get "/u/madeuppity/card.json"
        expect(response).not_to be_successful
      end

      it "returns partial response when inactive user" do
        user.update!(active: false)
        get "/u/#{user.username}/card.json"
        expect(response).to be_successful
        expect(response.parsed_body["user"]["inactive"]).to eq(true)
      end

      it "raises an error on invalid access" do
        Guardian.any_instance.expects(:can_see?).with(user).returns(false)
        get "/u/#{user.username}/card.json"
        expect(response).to be_forbidden
      end

      context "when hidden users" do
        before { user.user_option.update!(hide_profile: true) }

        it "returns the correct partial response when the user has messages enabled" do
          user.user_option.update!(allow_private_messages: true)
          get "/u/#{user.username}/card.json"
          expect(response).to be_successful
          expect(response.parsed_body["user"]["profile_hidden"]).to eq(true)
          expect(response.parsed_body["user"]["can_send_private_message_to_user"]).to eq(true)
        end

        it "returns the correct partial response when the user has messages disabled" do
          user.user_option.update!(allow_private_messages: false)
          get "/u/#{user.username}/card.json"
          expect(response).to be_successful
          expect(response.parsed_body["user"]["profile_hidden"]).to eq(true)
          expect(response.parsed_body["user"]["can_send_private_message_to_user"]).to eq(false)
        end
      end
    end
  end

  describe "staged user email visibility" do
    fab!(:staged_user) { Fabricate(:staged, email: "staged-primary@example.com") }
    fab!(:secondary_email) do
      Fabricate(:secondary_email, user: staged_user, email: "staged-secondary@example.com")
    end
    fab!(:email_change_request) do
      Fabricate(
        :email_change_request,
        user: staged_user,
        new_email: "staged-unconfirmed@example.com",
      )
    end

    before do
      SiteSetting.moderators_view_emails = false
      sign_in(moderator)
    end

    it "respects email visibility for staged users" do
      paths = ["/u/#{staged_user.username}.json", "/u/#{staged_user.username}/card.json"]

      paths.each do |path|
        get path

        expect(response).to have_http_status(:ok)
        user_json = response.parsed_body["user"]
        expect(user_json["email"]).to eq(nil)
        expect(user_json["secondary_emails"]).to eq(nil)
        expect(user_json["unconfirmed_emails"]).to eq(nil)
        expect(response.body).not_to include(staged_user.email)
        expect(response.body).not_to include(secondary_email.email)
        expect(response.body).not_to include(email_change_request.new_email)
      end

      SiteSetting.moderators_view_emails = true

      paths.each do |path|
        get path

        expect(response).to have_http_status(:ok)
        user_json = response.parsed_body["user"]
        expect(user_json["email"]).to eq(staged_user.email)
        expect(user_json["secondary_emails"]).to contain_exactly(secondary_email.email)
        expect(user_json["unconfirmed_emails"]).to contain_exactly(email_change_request.new_email)
      end
    end
  end

  describe "#cards" do
    fab!(:user) { Discourse.system_user }
    fab!(:user2, :user)

    before { user2.user_stat.update!(post_count: 1) }

    it "returns success" do
      get "/user-cards.json?user_ids=#{user.id},#{user2.id}"
      expect(response.status).to eq(200)
      parsed = response.parsed_body["users"]

      expect(parsed.map { |u| u["username"] }).to contain_exactly(user.username, user2.username)
    end

    it "returns 403 to anonymous users when profiles are hidden" do
      SiteSetting.hide_user_profiles_from_public = true
      get "/user-cards.json?user_ids=#{user.id},#{user2.id}"
      expect(response).to have_http_status(:forbidden)
    end

    context "when a requested user is inactive" do
      before do
        inactive_user.user_stat.update!(post_count: 1)
        inactive_user.user_profile.update!(bio_raw: "Inactive user bio")
      end

      it "does not include the inactive user for anonymous users" do
        get "/user-cards.json?user_ids=#{user2.id},#{inactive_user.id}"

        expect(response.status).to eq(200)
        expect(response.parsed_body["users"].map { |u| u["username"] }).to contain_exactly(
          user2.username,
        )
      end

      it "does not include the inactive user for regular users" do
        sign_in(another_user)

        get "/user-cards.json?user_ids=#{user2.id},#{inactive_user.id}"

        expect(response.status).to eq(200)
        expect(response.parsed_body["users"].map { |u| u["username"] }).to contain_exactly(
          user2.username,
        )
      end

      it "includes the inactive user for staff" do
        sign_in(moderator)

        get "/user-cards.json?user_ids=#{user2.id},#{inactive_user.id}"

        expect(response.status).to eq(200)
        expect(response.parsed_body["users"].map { |u| u["username"] }).to contain_exactly(
          user2.username,
          inactive_user.username,
        )
      end
    end

    context "when `hide_profile` user option is checked" do
      before { user2.user_option.update_columns(hide_profile: true) }

      it "does not include hidden profiles" do
        get "/user-cards.json?user_ids=#{user.id},#{user2.id}"
        expect(response.status).to eq(200)
        parsed = response.parsed_body["users"]

        expect(parsed.map { |u| u["username"] }).to contain_exactly(user.username)
      end

      it "does include hidden profiles when `allow_users_to_hide_profile` is false" do
        SiteSetting.allow_users_to_hide_profile = false

        get "/user-cards.json?user_ids=#{user.id},#{user2.id}"
        expect(response.status).to eq(200)
        parsed = response.parsed_body["users"]

        expect(parsed.map { |u| u["username"] }).to contain_exactly(user.username, user2.username)
      end
    end

    context "when plugins register user cards preloaders" do
      let(:plugin) { Plugin::Instance.new }
      let(:preloaded) { [] }

      before do
        user2.upsert_custom_fields("plugin_field" => "plugin value")

        plugin.register_user_cards_preloaded_custom_field(:plugin_field)
        plugin.register_user_cards_preloader do |users, guardian|
          users.each do |card_user|
            preloaded << [card_user.id, card_user.custom_fields["plugin_field"], guardian.user&.id]
          end
        end
      end

      after do
        DiscoursePluginRegistry.reset_register!(:user_cards_preloaded_custom_fields)
        DiscoursePluginRegistry.reset_register!(:user_cards_preloaders)
      end

      it "passes the visible users to the preloaders with plugin custom fields preloaded" do
        hidden_user = Fabricate(:user)
        hidden_user.user_option.update_columns(hide_profile: true)
        sign_in(another_user)

        get "/user-cards.json?user_ids=#{user.id},#{user2.id},#{hidden_user.id}"

        expect(response.status).to eq(200)
        expect(preloaded).to contain_exactly(
          [user.id, nil, another_user.id],
          [user2.id, "plugin value", another_user.id],
        )
        expect(response.parsed_body["users"].map { |card| card["custom_fields"] }).to all(be_blank)
      end

      it "skips preloaders of disabled plugins" do
        allow(plugin).to receive(:enabled?).and_return(false)

        get "/user-cards.json?user_ids=#{user.id},#{user2.id}"

        expect(response.status).to eq(200)
        expect(preloaded).to be_empty
      end
    end
  end

  describe "#badges" do
    it "renders fine by default" do
      get "/u/#{user1.username}/badges"
      expect(response.status).to eq(200)
      expect(response.headers["X-Robots-Tag"]).to eq("noindex")
    end

    it "prevents crawlers from indexing profile badges" do
      get "/u/#{user1.username}/badges", headers: { "User-Agent" => "Googlebot" }

      expect(response.status).to eq(200)
      expect(response.headers["X-Robots-Tag"]).to eq("noindex")
    end

    it "preserves nofollow when site-wide indexing is disabled" do
      SiteSetting.allow_index_in_robots_txt = false

      get "/u/#{user1.username}/badges", headers: { "User-Agent" => "Googlebot" }

      expect(response.status).to eq(200)
      expect(response.headers["X-Robots-Tag"]).to eq("noindex, nofollow")
    end

    it "fails if badges are disabled" do
      SiteSetting.enable_badges = false
      get "/u/#{user1.username}/badges"
      expect(response.status).to eq(404)
    end
  end

  describe "#account_created" do
    it "returns a message when no session is present" do
      get "/u/account-created"

      expect(response.status).to eq(200)

      body = response.body

      expect(body).to match(I18n.t("activation.missing_session"))
    end

    it "redirects when the user is logged in" do
      sign_in(user1)

      get "/u/account-created"

      expect(response).to redirect_to("/")
    end

    context "when cookies contains a destination URL" do
      it "redirects to the URL" do
        sign_in(user1)

        destination_url = "http://thisisasite.com/somepath"
        cookies[:destination_url] = destination_url

        get "/u/account-created"

        expect(response).to redirect_to(destination_url)
      end
    end

    context "when the user account is created" do
      include ApplicationHelper

      it "returns the message when set in the session" do
        user1 = create_user
        get "/u/account-created"

        expect(response.status).to eq(200)

        expect(response.body).to have_tag("script#data-preloaded") do |element|
          json = JSON.parse(element.current_scope.text)
          expect(json["accountCreated"]).to include(
            "{\"message\":\"#{I18n.t("login.activate_email", email: user1.email).gsub!("</", "<\\/")}\",\"show_controls\":true,\"username\":\"#{user1.username}\",\"email\":\"#{user1.email}\"}",
          )
        end
      end

      it "does not show controls or expose user details when the session user is already active" do
        created_user = create_user
        created_user.update!(active: true)

        get "/u/account-created"

        expect(response.status).to eq(200)
        expect(response.body).to have_tag("script#data-preloaded") do |element|
          preloaded = JSON.parse(element.current_scope.text)
          account_created = JSON.parse(preloaded["accountCreated"])
          expect(account_created["show_controls"]).to eq(false)
          expect(account_created).not_to have_key("username")
          expect(account_created).not_to have_key("email")
        end
      end
    end
  end

  describe "#search_users" do
    fab!(:topic)
    fab!(:user) do
      SearchIndexer.with_indexing do
        Fabricate(:user, username: "joecabot", name: "Lawrence Tierney")
      end
    end
    let(:post1) { Fabricate(:post, user: user, topic: topic) }
    let(:staged_user) { Fabricate(:user, staged: true) }

    before { SearchIndexer.enable }

    it "searches when provided the term only" do
      get "/u/search/users.json", params: { term: user.name.split(" ").last }
      expect(response.status).to eq(200)
      json = response.parsed_body
      expect(json["users"].map { |u| u["username"] }).to include(user.username)
    end

    context "when searching usernames" do
      it "does not expose members of hidden category moderation groups through can_review" do
        SiteSetting.enable_category_group_moderation = true
        hidden_category_mod = Fabricate(:user)
        ordinary_user = Fabricate(:user)
        group_owner = Fabricate(:user)
        hidden_group =
          Fabricate(
            :group,
            visibility_level: Group.visibility_levels[:owners],
            members_visibility_level: Group.visibility_levels[:owners],
          )
        hidden_group.add(hidden_category_mod)
        hidden_group.add_owner(group_owner)
        Fabricate(:category_moderation_group, group: hidden_group)
        params = {
          usernames: [hidden_category_mod.username, ordinary_user.username].join(","),
          can_review: true,
        }

        get "/u/search/users.json", params: params

        expect(response.status).to eq(200)
        expect(response.parsed_body["users"]).to be_empty

        sign_in(group_owner)
        get "/u/search/users.json", params: params

        expect(response.status).to eq(200)
        expect(
          response.parsed_body["users"].map { |found_user| found_user["username"] },
        ).to contain_exactly(hidden_category_mod.username)
      end

      it "searches when provided a list of usernames" do
        users = Fabricate.times(3, :user)

        get "/u/search/users.json", params: { usernames: users.map(&:username).join(",") }
        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["users"].map { |u| u["username"] }).to match_array(users.map(&:username))
      end

      it "excludes users hidden by the regular user search scope" do
        SiteSetting.must_approve_users = true

        visible_user = Fabricate(:user, username: "vis_user", approved: true)
        suspended_user =
          Fabricate(:user, username: "susp_user", approved: true, suspended_till: 1.year.from_now)
        inactive_user = Fabricate(:user, username: "inact_user", active: false, approved: true)
        unapproved_user = Fabricate(:user, username: "unapp_user", approved: false)
        staged_user = Fabricate(:user, username: "stage_user", approved: true, staged: true)

        get "/u/search/users.json",
            params: {
              usernames: [
                visible_user,
                suspended_user,
                inactive_user,
                unapproved_user,
                staged_user,
              ].map(&:username).join(","),
            }

        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["users"].map { |user| user["username"] }).to contain_exactly(
          visible_user.username,
        )
      end

      it "searches groups if include_groups = true" do
        users = Fabricate.times(3, :user)
        group = Fabricate(:group)

        sign_in(user)

        get "/u/search/users.json",
            params: {
              usernames: [group.name, users.first.username].join(","),
              include_groups: true,
            }
        expect(response.status).to eq(200)
        json = response.parsed_body

        expect(json["users"].map { |u| u["username"] }).to contain_exactly(users.first.username)
        expect(json["groups"].map { |u| u["name"] }).to contain_exactly(group.name)
      end

      it "finds groups whose names have capitals" do
        group = Fabricate(:group, name: "Support_Team")

        sign_in(user)

        get "/u/search/users.json", params: { usernames: "Support_Team", include_groups: true }
        expect(response.status).to eq(200)

        expect(response.parsed_body["groups"].map { |g| g["name"] }).to contain_exactly(group.name)
      end
    end

    it "searches when provided the topic only" do
      post1

      get "/u/search/users.json", params: { topic_id: topic.id }
      expect(response.status).to eq(200)
      json = response.parsed_body
      expect(json["users"].map { |u| u["username"] }).to include(user.username)
    end

    it "searches when provided the term and topic" do
      post1

      get "/u/search/users.json", params: { term: user.name.split(" ").last, topic_id: topic.id }

      expect(response.status).to eq(200)
      json = response.parsed_body
      expect(json["users"].map { |u| u["username"] }).to include(user.username)
    end

    context "in a topic" do
      it "brings first the replied to user" do
        get "/u/search/users.json",
            params: {
              term: "",
              topic_id: topic.id,
              prioritized_user_id: post1.user_id,
            }

        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["users"].map { |u| u["username"] }).to include(user.username)
        expect(json["users"].first["username"]).to eq(user.username)
      end

      it "respects the term when replying to a post" do
        other_user = Fabricate(:user, username: "other_user")
        get "/u/search/users.json",
            params: {
              term: other_user.username,
              topic_id: topic.id,
              prioritized_user_id: post1.user_id,
            }

        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["users"].map { |u| u["username"] }).to include(other_user.username)
        expect(json["users"].first["username"]).to eq(other_user.username)
      end
    end

    it "searches only for users who have access to private topic" do
      searching_user = Fabricate(:user)
      privileged_user =
        Fabricate(:user, trust_level: 4, username: "joecabit", name: "Lawrence Tierney")
      privileged_group = Fabricate(:group)
      privileged_group.add(searching_user)
      privileged_group.add(privileged_user)
      privileged_group.save

      category = Fabricate(:category)
      category.set_permissions(privileged_group => :readonly)
      category.save

      private_topic = Fabricate(:topic, category: category)

      sign_in(searching_user)
      get "/u/search/users.json",
          params: {
            term: user.name.split(" ").last,
            topic_id: private_topic.id,
            topic_allowed_users: "true",
          }

      expect(response.status).to eq(200)
      json = response.parsed_body
      expect(json["users"].map { |u| u["username"] }).to_not include(user.username)
      expect(json["users"].map { |u| u["username"] }).to include(privileged_user.username)
    end

    it "filters last-seen suggestions by category member visibility only for allowed-user searches" do
      SiteSetting.hide_new_user_profiles = false
      searching_user = Fabricate(:user, last_seen_at: 1.day.ago)
      hidden_member = Fabricate(:user, last_seen_at: 1.minute.from_now)
      large_group_member = Fabricate(:user, last_seen_at: 2.minutes.from_now)
      admin = Fabricate(:admin, last_seen_at: 3.minutes.from_now)
      global_user = Fabricate(:user, last_seen_at: 4.minutes.from_now)
      hidden_access_group =
        Fabricate(:group, members_visibility_level: Group.visibility_levels[:owners])
      large_visible_access_group =
        Fabricate(:group, members_visibility_level: Group.visibility_levels[:public])
      hidden_access_group.add(searching_user)
      hidden_access_group.add(hidden_member)
      large_visible_access_group.add(large_group_member)
      large_visible_access_group.update_column(:user_count, UserSearch::MAX_SIZE_PRIORITY_MENTION)

      category = Fabricate(:category)
      category.set_permissions(
        hidden_access_group => :readonly,
        large_visible_access_group => :readonly,
      )
      category.save!
      topic = Fabricate(:topic, user: searching_user, category: category)

      sign_in(searching_user)
      params = {
        term: "",
        topic_id: topic.id,
        topic_allowed_users: "true",
        last_seen_users: true,
        limit: 10,
      }
      get "/u/search/users.json", params: params

      expect(response.status).to eq(200)
      usernames = response.parsed_body["users"].map { |user| user["username"] }
      expect(usernames).to include(admin.username, large_group_member.username)
      expect(usernames).not_to include(hidden_member.username)

      hidden_access_group.update!(
        visibility_level: Group.visibility_levels[:owners],
        members_visibility_level: Group.visibility_levels[:public],
      )
      get "/u/search/users.json", params: params

      expect(response.status).to eq(200)
      usernames = response.parsed_body["users"].map { |user| user["username"] }
      expect(usernames).to include(large_group_member.username)
      expect(usernames).not_to include(hidden_member.username)

      hidden_access_group.update!(visibility_level: Group.visibility_levels[:public])
      get "/u/search/users.json", params: params

      expect(response.status).to eq(200)
      expect(response.parsed_body["users"].map { |user| user["username"] }).to include(
        admin.username,
        hidden_member.username,
        large_group_member.username,
      )

      get "/u/search/users.json", params: params.merge(topic_allowed_users: "false")

      expect(response.status).to eq(200)
      expect(response.parsed_body["users"].map { |user| user["username"] }).to include(
        global_user.username,
      )
    end

    it "does not reveal hidden category-access members through term or username searches",
       :aggregate_failures do
      searching_user = Fabricate(:user, last_seen_at: 1.day.ago)
      hidden_member = Fabricate(:user, username: "secretivemember", last_seen_at: 1.minute.ago)
      participant = Fabricate(:user, username: "knownparticipant", last_seen_at: 1.minute.ago)
      access_group = Fabricate(:group, members_visibility_level: Group.visibility_levels[:owners])
      access_group.add(searching_user)
      access_group.add(hidden_member)
      access_group.add(participant)

      category = Fabricate(:category)
      category.set_permissions(access_group => :readonly)
      category.save!
      topic = Fabricate(:topic, user: searching_user, category: category)
      Fabricate(:post, topic: topic, user: participant)

      sign_in(searching_user)

      params = { topic_id: topic.id, topic_allowed_users: "true" }

      get "/u/search/users.json",
          params: params.merge(term: hidden_member.username, last_seen_users: true)
      expect(response.status).to eq(200)
      expect(response.parsed_body["users"].map { |user| user["username"] }).not_to include(
        hidden_member.username,
      )

      get "/u/search/users.json", params: params.merge(term: "secretive")
      expect(response.status).to eq(200)
      expect(response.parsed_body["users"].map { |user| user["username"] }).not_to include(
        hidden_member.username,
      )

      get "/u/search/users.json", params: params.merge(usernames: hidden_member.username)
      expect(response.status).to eq(200)
      expect(response.parsed_body["users"].map { |user| user["username"] }).not_to include(
        hidden_member.username,
      )

      get "/u/search/users.json", params: params.merge(term: participant.username)
      expect(response.status).to eq(200)
      expect(response.parsed_body["users"].map { |user| user["username"] }).to include(
        participant.username,
      )

      access_group.update!(members_visibility_level: Group.visibility_levels[:public])

      get "/u/search/users.json", params: params.merge(term: hidden_member.username)
      expect(response.status).to eq(200)
      expect(response.parsed_body["users"].map { |user| user["username"] }).to include(
        hidden_member.username,
      )
    end

    it "does not treat hidden posts as observable topic participation", :aggregate_failures do
      searching_user = Fabricate(:user)
      hidden_post_author = Fabricate(:user, username: "hiddenpostauthor")
      visible_participant = Fabricate(:user, username: "visibleparticipant")
      access_group = Fabricate(:group, members_visibility_level: Group.visibility_levels[:owners])
      access_group.add(searching_user)
      access_group.add(hidden_post_author)
      access_group.add(visible_participant)

      category = Fabricate(:category)
      category.set_permissions(access_group => :readonly)
      category.save!
      topic = Fabricate(:topic, user: searching_user, category: category)
      hidden_post = Fabricate(:post, topic: topic, user: hidden_post_author, hidden: true)
      Fabricate(:post, topic: topic, user: visible_participant)

      sign_in(searching_user)

      expect(searching_user.guardian.can_see_post?(hidden_post)).to eq(false)

      get "/u/search/users.json",
          params: {
            term: hidden_post_author.username,
            topic_id: topic.id,
            topic_allowed_users: "true",
          }
      expect(response.status).to eq(200)
      expect(response.parsed_body["users"].map { |user| user["username"] }).not_to include(
        hidden_post_author.username,
      )

      get "/u/search/users.json",
          params: {
            term: visible_participant.username,
            topic_id: topic.id,
            topic_allowed_users: "true",
          }
      expect(response.status).to eq(200)
      expect(response.parsed_body["users"].map { |user| user["username"] }).to include(
        visible_participant.username,
      )

      get "/u/search/users.json",
          params: {
            term: "",
            topic_id: topic.id,
            topic_allowed_users: "true",
          }
      expect(response.status).to eq(200)
      expect(response.parsed_body["users"].map { |user| user["username"] }).to contain_exactly(
        visible_participant.username,
      )
    end

    it "interprets blank category id correctly" do
      pm_topic = Fabricate(:private_message_post).topic
      sign_in(pm_topic.user)
      get "/u/search/users.json", params: { term: "", topic_id: pm_topic.id, category_id: "" }
      expect(response.status).to eq(200)
    end

    describe "when limit params is invalid" do
      include_examples "invalid limit params",
                       "/u/search/users.json",
                       described_class::SEARCH_USERS_LIMIT
    end

    context "when `enable_names` is true" do
      before { SiteSetting.enable_names = true }

      it "returns names" do
        get "/u/search/users.json", params: { term: user.name }
        json = response.parsed_body
        expect(json["users"].map { |u| u["name"] }).to include(user.name)
      end
    end

    context "when `enable_names` is false" do
      before { SiteSetting.enable_names = false }

      it "returns names" do
        get "/u/search/users.json", params: { term: user.name }
        json = response.parsed_body
        expect(json["users"].map { |u| u["name"] }).not_to include(user.name)
      end
    end

    context "with groups" do
      fab!(:mentionable_group) do
        Fabricate(
          :group,
          mentionable_level: Group::ALIAS_LEVELS[:everyone],
          messageable_level: Group::ALIAS_LEVELS[:nobody],
          visibility_level: Group.visibility_levels[:public],
          name: "aaa1bbb",
        )
      end

      fab!(:mentionable_group_2) do
        Fabricate(
          :group,
          mentionable_level: Group::ALIAS_LEVELS[:everyone],
          messageable_level: Group::ALIAS_LEVELS[:nobody],
          visibility_level: Group.visibility_levels[:logged_on_users],
          name: "bbb1aaa",
        )
      end

      fab!(:messageable_group) do
        Fabricate(
          :group,
          mentionable_level: Group::ALIAS_LEVELS[:nobody],
          messageable_level: Group::ALIAS_LEVELS[:everyone],
          visibility_level: Group.visibility_levels[:logged_on_users],
          name: "ccc1aaa",
        )
      end

      fab!(:private_group) do
        Fabricate(
          :group,
          mentionable_level: Group::ALIAS_LEVELS[:members_mods_and_admins],
          messageable_level: Group::ALIAS_LEVELS[:members_mods_and_admins],
          visibility_level: Group.visibility_levels[:members],
          name: "ddd1aaa",
        )
      end

      describe "when signed in" do
        before { sign_in(user) }

        it "correctly sorts on prefix" do
          get "/u/search/users.json", params: { include_groups: "true", term: "bbb" }

          expect(response.status).to eq(200)
          groups = response.parsed_body["groups"]

          expect(groups.map { |g| g["name"] }).to eq(%w[bbb1aaa aaa1bbb])
        end

        it "does not search for groups if there is no term" do
          get "/u/search/users.json", params: { include_groups: "true" }

          expect(response.status).to eq(200)

          groups = response.parsed_body["groups"]
          expect(groups).to eq(nil)
        end

        it "only returns visible groups" do
          get "/u/search/users.json", params: { include_groups: "true", term: "a" }

          expect(response.status).to eq(200)

          groups = response.parsed_body["groups"]

          expect(groups.map { |group| group["name"] }).to_not include(private_group.name)
        end

        it "allows plugins to register custom groups filter" do
          get "/u/search/users.json", params: { include_groups: "true", term: "a" }

          expect(response.status).to eq(200)
          groups = response.parsed_body["groups"]
          expect(groups.count).to eq(6)

          plugin = Plugin::Instance.new
          plugin.register_groups_callback_for_users_search_controller_action(
            :admins_filter,
          ) { |original_groups, user| original_groups.where(name: "admins") }
          get "/u/search/users.json",
              params: {
                include_groups: "true",
                admins_filter: "true",
                term: "a",
              }
          expect(response.status).to eq(200)
          groups = response.parsed_body["groups"]
          expect(groups).to eq([{ "name" => "admins", "full_name" => "Admins" }])

          DiscoursePluginRegistry.reset!
        end

        it "allows plugins to use apply modifiers to the groups filter" do
          get "/u/search/users.json", params: { include_groups: "true", term: "a" }

          expect(response.status).to eq(200)
          initial_groups = response.parsed_body["groups"]
          expect(initial_groups.count).to eq(6)

          Plugin::Instance
            .new
            .register_modifier(:groups_for_users_search) do |groups|
              groups.where(name: initial_groups.first["name"])
            end

          get "/u/search/users.json", params: { include_groups: "true", term: "a" }
          expect(response.status).to eq(200)
          expect(response.parsed_body["groups"].count).to eq(1)

          DiscoursePluginRegistry.reset!
        end

        it "works when the modifier to the groups filter introduces a join with a conflicting name fields like `id` for example" do
          %i[
            include_groups
            include_mentionable_groups
            include_messageable_groups
          ].each do |param_name|
            get "/u/search/users.json", params: { param_name => "true", :term => "a" }

            expect(response.status).to eq(200)

            Plugin::Instance
              .new
              .register_modifier(:groups_for_users_search) do |groups|
                # a join with a conflicting name field (id) is introduced here
                # we expect the query to work correctly
                groups.left_joins(:users).where(users: { admin: true })
              end

            get "/u/search/users.json", params: { param_name => "true", :term => "a" }
            expect(response.status).to eq(200) # the conflict would cause a 500 error

            DiscoursePluginRegistry.reset!
          end
        end

        it "doesn't search for groups" do
          get "/u/search/users.json",
              params: {
                include_mentionable_groups: "false",
                include_messageable_groups: "false",
                term: "a",
              }

          expect(response.status).to eq(200)
          expect(response.parsed_body).not_to have_key(:groups)
        end

        it "searches for messageable groups" do
          get "/u/search/users.json",
              params: {
                include_mentionable_groups: "false",
                include_messageable_groups: "true",
                term: "a",
              }

          expect(response.status).to eq(200)

          expect(response.parsed_body["groups"].map { |group| group["name"] }).to contain_exactly(
            messageable_group.name,
            Group.find(Group::AUTO_GROUPS[:moderators]).name,
          )
        end

        it "includes per-group messageable flag when both include_groups and include_messageable_groups are true" do
          admin_only_group =
            Fabricate(
              :group,
              visibility_level: Group.visibility_levels[:public],
              messageable_level: Group::ALIAS_LEVELS[:only_admins],
              name: "admins1only",
            )

          get "/u/search/users.json",
              params: {
                include_groups: "true",
                include_messageable_groups: "true",
                term: "a",
              }

          expect(response.status).to eq(200)
          groups_by_name = response.parsed_body["groups"].index_by { |g| g["name"] }

          expect(groups_by_name[messageable_group.name]["messageable"]).to eq(true)
          expect(groups_by_name[admin_only_group.name]["messageable"]).to eq(false)
          expect(groups_by_name[mentionable_group.name]["messageable"]).to eq(false)
        end

        it "searches for mentionable groups" do
          get "/u/search/users.json",
              params: {
                include_messageable_groups: "false",
                include_mentionable_groups: "true",
                term: "a",
              }

          expect(response.status).to eq(200)

          groups = response.parsed_body["groups"]

          expect(groups.map { |group| group["name"] }).to contain_exactly(
            mentionable_group.name,
            mentionable_group_2.name,
          )
        end
      end

      describe "when not signed in" do
        it "omits mentionable and messageable groups" do
          get "/u/search/users.json",
              params: {
                include_mentionable_groups: "false",
                include_messageable_groups: "false",
                term: "a",
              }

          expect(response.status).to eq(200)
          expect(response.parsed_body).not_to have_key(:groups)

          get "/u/search/users.json",
              params: {
                include_mentionable_groups: "false",
                include_messageable_groups: "true",
                term: "a",
              }

          expect(response.status).to eq(200)
          expect(response.parsed_body).not_to have_key(:groups)

          get "/u/search/users.json",
              params: {
                include_messageable_groups: "false",
                include_mentionable_groups: "true",
                term: "a",
              }

          expect(response.status).to eq(200)
          expect(response.parsed_body).not_to have_key(:groups)
        end
      end

      describe "when searching by group name" do
        fab!(:exclusive_group, :group)

        it "return results if the user is a group member" do
          exclusive_group.add(user)

          get "/u/search/users.json", params: { group: exclusive_group.name, term: user.username }

          expect(users_found).to contain_exactly(user.username)
        end

        it "does not return results if the user is not a group member" do
          get "/u/search/users.json", params: { group: exclusive_group.name, term: user.username }

          expect(users_found).to be_empty
        end

        it "returns results if the user is member of one of the groups" do
          exclusive_group.add(user)

          get "/u/search/users.json",
              params: {
                groups: [exclusive_group.name],
                term: user.username,
              }

          expect(users_found).to contain_exactly(user.username)
        end

        it "does not return results if the user is not a member of the groups" do
          get "/u/search/users.json",
              params: {
                groups: [exclusive_group.name],
                term: user.username,
              }

          expect(users_found).to be_empty
        end

        it "does not let an anon user enumerate members of a group it cannot see" do
          hidden =
            Fabricate(
              :group,
              visibility_level: Group.visibility_levels[:logged_on_users],
              members_visibility_level: Group.visibility_levels[:public],
            )
          hidden.add(user)

          get "/u/search/users.json", params: { group: hidden.name, term: user.username }

          expect(response.status).to eq(403)
        end

        it "lets a signed-in user filter by a non-public group they can see" do
          sign_in(user)
          group =
            Fabricate(
              :group,
              visibility_level: Group.visibility_levels[:logged_on_users],
              members_visibility_level: Group.visibility_levels[:public],
            )
          member = Fabricate(:user, username: "visiblemember")
          group.add(member)

          get "/u/search/users.json", params: { group: group.name, term: "visiblemember" }

          expect(response.status).to eq(200)
          expect(users_found).to include("visiblemember")
        end

        it "returns no results rather than erroring for a group that does not exist" do
          sign_in(user)

          get "/u/search/users.json", params: { group: "does_not_exist", term: user.username }

          expect(response.status).to eq(200)
          expect(users_found).to be_empty
        end

        def users_found
          response.parsed_body["users"].map { |u| u["username"] }
        end
      end
    end

    context "with `include_staged_users`" do
      it "does not include staged users for public callers" do
        get "/u/search/users.json", params: { term: staged_user.name, include_staged_users: true }

        expect(response.status).to eq(200)
        expect(
          response.parsed_body["users"].map { |found_user| found_user["name"] },
        ).not_to include(staged_user.name)
      end

      it "includes staged users for staff callers" do
        sign_in(Fabricate(:admin))

        get "/u/search/users.json", params: { term: staged_user.name, include_staged_users: true }

        expect(response.status).to eq(200)
        expect(response.parsed_body["users"].map { |found_user| found_user["name"] }).to include(
          staged_user.name,
        )
      end

      it "does not allow last-seen suggestions when staged users are included" do
        sign_in(Fabricate(:admin))

        get "/u/search/users.json", params: { include_staged_users: true, last_seen_users: true }

        expect(response.status).to eq(200)
        expect(response.parsed_body["users"]).to be_empty
      end

      it "doesn't include staged users when the param is not passed" do
        get "/u/search/users.json", params: { term: staged_user.name }
        json = response.parsed_body
        expect(json["users"].map { |u| u["name"] }).not_to include(staged_user.name)
      end

      it "doesn't include staged users when the param explicitly set to false" do
        get "/u/search/users.json", params: { term: staged_user.name, include_staged_users: false }
        json = response.parsed_body
        expect(json["users"].map { |u| u["name"] }).not_to include(staged_user.name)
      end
    end

    context "with `last_seen_users`" do
      it "returns results when the param is true" do
        get "/u/search/users.json", params: { last_seen_users: true }

        json = response.parsed_body
        expect(json["users"]).not_to be_empty
      end

      it "respects limit parameter at the same time" do
        limit = 3
        get "/u/search/users.json", params: { last_seen_users: true, limit: limit }

        json = response.parsed_body
        expect(json["users"]).not_to be_empty
        expect(json["users"].size).to eq(limit)
      end
    end

    it "returns avatar_template" do
      get "/u/search/users.json", params: { term: user.username }
      expect(response.status).to eq(200)
      json = response.parsed_body
      expect(json["users"][0]).to have_key("avatar_template")
      expect(json["users"][0]["avatar_template"]).to eq(
        "/letter_avatar_proxy/v4/letter/j/f475e1/{size}.png",
      )
    end

    describe "#status" do
      it "returns user status if enabled in site settings" do
        SiteSetting.enable_user_status = true
        emoji = "tooth"
        description = "off to dentist"
        user.set_status!(description, emoji)

        get "/u/search/users.json", params: { term: user.name }

        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["users"][0]).to have_key("status")
        expect(json["users"][0]["status"]["description"]).to eq(description)
        expect(json["users"][0]["status"]["emoji"]).to eq(emoji)
      end

      it "doesn't return user status if disabled in site settings" do
        SiteSetting.enable_user_status = false
        user.set_status!("off to dentist", "tooth")

        get "/u/search/users.json", params: { term: user.name }

        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["users"][0]).not_to have_key("status")
      end
    end
  end
end
