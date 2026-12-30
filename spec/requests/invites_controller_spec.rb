# frozen_string_literal: true

RSpec.describe InvitesController do
  fab!(:admin)
  fab!(:user) { Fabricate(:user, trust_level: TrustLevel[2]) }

  describe "#show" do
    fab!(:invite)

    # These cover the legacy invite flow, which the email code flow replaces
    # when enable_local_logins_via_code is on. Examples that exercise the code
    # flow enable it for themselves.
    before { SiteSetting.enable_local_logins_via_code = false }

    it "shows the accept invite page" do
      get "/invites/#{invite.invite_key}"
      expect(response.status).to eq(200)
      expect(response.body).to have_tag(
        :script,
        with: {
          "data-discourse-entrypoint" => "discourse",
        },
      )
      expect(response.body).not_to include(invite.email)
      expect(response.body).to_not include(
        I18n.t(
          "invite.not_found_template",
          site_name: SiteSetting.title,
          base_url: Discourse.base_url,
        ),
      )

      expect(response.body).to have_tag("script#data-preloaded") do |element|
        json = JSON.parse(element.current_scope.text)
        invite_info = JSON.parse(json["invite_info"])
        expect(invite_info["username"]).to eq("")
        expect(invite_info["email"]).to eq("i*****g@a***********e.ooo")
      end
    end

    it "includes unobfuscated email when email_token present" do
      get "/invites/#{invite.invite_key}?t=#{invite.email_token}"
      expect(response.status).to eq(200)
      expect(response.body).to include(invite.email)

      expect(response.body).to have_tag("script#data-preloaded") do |element|
        json = JSON.parse(element.current_scope.text)
        invite_info = JSON.parse(json["invite_info"])
        expect(invite_info["username"]).to eq("") # Default is that we don't use emails to suggest usernames
        expect(invite_info["email"]).to eq(invite.email)
      end
    end

    it "does not treat a legacy email token as verification when invite codes are enabled" do
      SiteSetting.enable_local_logins_via_code = true
      user_field = Fabricate(:user_field)
      staged_user = Fabricate(:user, staged: true, email: invite.email)
      staged_user.set_user_field(user_field.id, "private value")
      staged_user.save_custom_fields

      get "/invites/#{invite.invite_key}?t=#{invite.email_token}"

      expect(response.status).to eq(200)
      expect(response.body).to have_tag("script#data-preloaded") do |element|
        json = JSON.parse(element.current_scope.text)
        invite_info = JSON.parse(json["invite_info"])
        expect(invite_info["email"]).to eq("i*****g@a***********e.ooo")
        expect(invite_info["email_verified_by_link"]).to eq(false)
        expect(invite_info["username"]).not_to eq(staged_user.username)
        expect(invite_info["user_fields"]).to be_nil
      end
    end

    shared_examples "redeeming a legacy email invitation token" do |disabled_setting:|
      it "returns the invitation with its email verified by the link" do
        SiteSetting.enable_local_logins_via_code = true
        SiteSetting.public_send("#{disabled_setting}=", false)
        enable_auth_provider(:google_oauth2)

        get "/invites/#{invite.invite_key}?t=#{invite.email_token}"

        expect(response.status).to eq(200)
        expect(response.body).to have_tag("script#data-preloaded") do |element|
          invite_info = JSON.parse(JSON.parse(element.current_scope.text)["invite_info"])
          expect(invite_info["email"]).to eq(invite.email)
          expect(invite_info["email_verified_by_link"]).to eq(true)
        end
      end
    end

    context "with enable_local_logins disabled" do
      include_examples "redeeming a legacy email invitation token",
                       disabled_setting: :enable_local_logins
    end

    context "with enable_local_logins_via_email disabled" do
      include_examples "redeeming a legacy email invitation token",
                       disabled_setting: :enable_local_logins_via_email
    end

    context "when email data is present in authentication data" do
      before { server_session[:authentication] = { email: invite.email } }

      it "shows unobfuscated email" do
        get "/invites/#{invite.invite_key}"
        expect(response.status).to eq(200)
        expect(response.body).to_not have_tag(:body, with: { class: "no-ember" })
        expect(response.body).to include(invite.email)
        expect(response.body).not_to include("i*****g@a***********e.ooo")
      end
    end

    it "does not expose staged user fields without email verification" do
      user_field = Fabricate(:user_field)
      staged_user = Fabricate(:user, staged: true, email: invite.email)
      staged_user.set_user_field(user_field.id, "some value")
      staged_user.save_custom_fields

      get "/invites/#{invite.invite_key}"
      expect(response.body).to have_tag("script#data-preloaded") do |element|
        json = JSON.parse(element.current_scope.text)
        invite_info = JSON.parse(json["invite_info"])
        expect(invite_info["username"]).not_to eq(staged_user.username)
        expect(invite_info["user_fields"]).to be_nil
      end
    end

    it "does not expose staged user fields when authentication email is unverified" do
      user_field = Fabricate(:user_field)
      staged_user = Fabricate(:user, staged: true, email: invite.email)
      staged_user.set_user_field(user_field.id, "some value")
      staged_user.save_custom_fields

      server_session[:authentication] = { email: invite.email, email_valid: false }

      get "/invites/#{invite.invite_key}"
      expect(response.body).to have_tag("script#data-preloaded") do |element|
        json = JSON.parse(element.current_scope.text)
        invite_info = JSON.parse(json["invite_info"])
        expect(invite_info["email"]).to eq(invite.email)
        expect(invite_info["user_fields"]).to be_nil
      end
    end

    it "shows staged user fields when authentication email is verified" do
      user_field = Fabricate(:user_field)
      staged_user = Fabricate(:user, staged: true, email: invite.email)
      staged_user.set_user_field(user_field.id, "some value")
      staged_user.save_custom_fields

      server_session[:authentication] = { email: invite.email, email_valid: true }

      get "/invites/#{invite.invite_key}"
      expect(response.body).to have_tag("script#data-preloaded") do |element|
        json = JSON.parse(element.current_scope.text)
        invite_info = JSON.parse(json["invite_info"])
        expect(invite_info["username"]).to eq(staged_user.username)
        expect(invite_info["user_fields"][user_field.id.to_s]).to eq("some value")
      end
    end

    it "shows staged user fields when email is verified by link token" do
      user_field = Fabricate(:user_field)
      staged_user = Fabricate(:user, staged: true, email: invite.email)
      staged_user.set_user_field(user_field.id, "some value")
      staged_user.save_custom_fields

      get "/invites/#{invite.invite_key}?t=#{invite.email_token}"
      expect(response.body).to have_tag("script#data-preloaded") do |element|
        json = JSON.parse(element.current_scope.text)
        invite_info = JSON.parse(json["invite_info"])
        expect(invite_info["username"]).to eq(staged_user.username)
        expect(invite_info["user_fields"][user_field.id.to_s]).to eq("some value")
      end
    end

    it "includes token validity boolean" do
      get "/invites/#{invite.invite_key}"
      expect(response.body).to have_tag("script#data-preloaded") do |element|
        json = JSON.parse(element.current_scope.text)
        invite_info = JSON.parse(json["invite_info"])
        expect(invite_info["email_verified_by_link"]).to eq(false)
      end

      get "/invites/#{invite.invite_key}?t=#{invite.email_token}"
      expect(response.body).to have_tag("script#data-preloaded") do |element|
        json = JSON.parse(element.current_scope.text)
        invite_info = JSON.parse(json["invite_info"])
        expect(invite_info["email_verified_by_link"]).to eq(true)
      end
    end

    describe "logged in user viewing an invite" do
      fab!(:group)

      before { sign_in(user) }

      it "automatically redirects to the topic if the user can access it" do
        invite.update!(topics: [Fabricate(:topic)])

        get "/invites/#{invite.invite_key}"
        expect(response.status).to eq(302)
        expect(response.location).to eq(invite.topics.first.url)
      end

      it "doesn't automatically redirect to the topic if the user can't access it" do
        secret_group = Fabricate(:group)
        invite.update!(
          topics: [Fabricate(:topic, category: Fabricate(:private_category, group: secret_group))],
        )

        get "/invites/#{invite.invite_key}"
        expect(response.status).to eq(200)
      end

      it "doesn't automatically redirect to the topic if the invite has expired" do
        invite.update!(topics: [Fabricate(:topic)])
        invite.update!(expires_at: 1.day.ago)

        get "/invites/#{invite.invite_key}"
        expect(response.status).to eq(200)

        expect(response.body).to have_tag(:body, with: { class: "no-ember" })
        expect(response.body).to include(I18n.t("invite.expired", base_url: Discourse.base_url))
      end

      it "shows the accept invite page when the user can access the topic, but the invite would also add them to a group" do
        invite.update!(topics: [Fabricate(:topic)])
        InvitedGroup.create!(invite: invite, group: group)

        get "/invites/#{invite.invite_key}"
        expect(response.status).to eq(200)
        expect(response.body).not_to have_tag(:body, with: { class: "no-ember" })
        expect(response.body).not_to include(
          I18n.t(
            "invite.not_found_template",
            site_name: SiteSetting.title,
            base_url: Discourse.base_url,
          ),
        )
      end

      it "automatically redirects to the topic if the user can access it, and they're already a member of the invite group" do
        invite.update!(topics: [Fabricate(:topic)])

        group.add(user)
        InvitedGroup.create!(invite: invite, group: group)

        get "/invites/#{invite.invite_key}"
        expect(response.status).to eq(302)
        expect(response.location).to eq(invite.topics.first.url)
      end

      it "shows the accept invite page when user's email matches the invite email" do
        invite.update_columns(email: user.email)

        get "/invites/#{invite.invite_key}"
        expect(response.status).to eq(200)
        expect(response.body).to_not have_tag(:body, with: { class: "no-ember" })
        expect(response.body).not_to include(
          I18n.t(
            "invite.not_found_template",
            site_name: SiteSetting.title,
            base_url: Discourse.base_url,
          ),
        )

        expect(response.body).to have_tag("script#data-preloaded") do |element|
          json = JSON.parse(element.current_scope.text)
          invite_info = JSON.parse(json["invite_info"])
          expect(invite_info["username"]).to eq(user.username)
          expect(invite_info["email"]).to eq(user.email)
          expect(invite_info["existing_user_id"]).to eq(user.id)
          expect(invite_info["existing_user_can_redeem"]).to eq(true)
        end
      end

      it "shows the accept invite page when user's email domain matches the domain an invite link is restricted to" do
        invite.update!(email: nil, domain: "discourse.org")
        user.update!(email: "someguy@discourse.org")

        get "/invites/#{invite.invite_key}"
        expect(response.status).to eq(200)
        expect(response.body).to_not have_tag(:body, with: { class: "no-ember" })
        expect(response.body).not_to include(
          I18n.t(
            "invite.not_found_template",
            site_name: SiteSetting.title,
            base_url: Discourse.base_url,
          ),
        )

        expect(response.body).to have_tag("script#data-preloaded") do |element|
          json = JSON.parse(element.current_scope.text)
          invite_info = JSON.parse(json["invite_info"])
          expect(invite_info["username"]).to eq(user.username)
          expect(invite_info["email"]).to eq(user.email)
          expect(invite_info["existing_user_id"]).to eq(user.id)
          expect(invite_info["existing_user_can_redeem"]).to eq(true)
        end
      end

      it "does not allow the user to accept the invite when their email domain does not match the domain of the invite" do
        user.update!(email: "someguy@discourse.com")
        invite.update!(email: nil, domain: "discourse.org")

        get "/invites/#{invite.invite_key}"
        expect(response.status).to eq(200)

        expect(response.body).to have_tag("script#data-preloaded") do |element|
          json = JSON.parse(element.current_scope.text)
          invite_info = JSON.parse(json["invite_info"])
          expect(invite_info["existing_user_can_redeem"]).to eq(false)
          expect(invite_info["existing_user_can_redeem_error"]).to eq(
            I18n.t("invite.existing_user_cannot_redeem"),
          )
        end
      end

      it "does not allow the user to accept the invite when their email does not match the invite" do
        invite.update_columns(email: "notuseremail@discourse.org")

        get "/invites/#{invite.invite_key}"
        expect(response.status).to eq(200)

        expect(response.body).to have_tag("script#data-preloaded") do |element|
          json = JSON.parse(element.current_scope.text)
          invite_info = JSON.parse(json["invite_info"])
          expect(invite_info["existing_user_can_redeem"]).to eq(false)
        end
      end

      it "does not allow the user to accept the invite when a multi-use invite link has already been redeemed by the user" do
        invite.update!(email: nil, max_redemptions_allowed: 10)
        expect(invite.redeem(redeeming_user: user)).not_to eq(nil)

        get "/invites/#{invite.invite_key}"
        expect(response.status).to eq(200)

        expect(response.body).to have_tag("script#data-preloaded") do |element|
          json = JSON.parse(element.current_scope.text)
          invite_info = JSON.parse(json["invite_info"])
          expect(invite_info["existing_user_id"]).to eq(user.id)
          expect(invite_info["existing_user_can_redeem"]).to eq(false)
          expect(invite_info["existing_user_can_redeem_error"]).to eq(
            I18n.t("invite.existing_user_already_redemeed"),
          )
        end
      end

      it "allows the user to accept the invite when its an invite link that they have not redeemed" do
        invite.update!(email: nil, max_redemptions_allowed: 10)

        get "/invites/#{invite.invite_key}"
        expect(response.status).to eq(200)

        expect(response.body).to have_tag("script#data-preloaded") do |element|
          json = JSON.parse(element.current_scope.text)
          invite_info = JSON.parse(json["invite_info"])
          expect(invite_info["existing_user_id"]).to eq(user.id)
          expect(invite_info["existing_user_can_redeem"]).to eq(true)
        end
      end
    end

    context "when new registrations are disabled" do
      fab!(:group)

      before do
        SiteSetting.allow_new_registrations = false
        invite.update!(email: nil, max_redemptions_allowed: 10)
        InvitedGroup.create!(invite: invite, group: group)
      end

      it "blocks anonymous visitors with the registration-disabled error" do
        get "/invites/#{invite.invite_key}"
        expect(response.status).to eq(200)
        expect(response.body).to have_tag(:body, with: { class: "no-ember" })
        expect(response.body).to include(I18n.t("login.new_registrations_disabled"))
      end

      it "still shows the accept invite page to an existing logged-in user" do
        sign_in(user)

        get "/invites/#{invite.invite_key}"
        expect(response.status).to eq(200)
        expect(response.body).not_to have_tag(:body, with: { class: "no-ember" })
        expect(response.body).not_to include(I18n.t("login.new_registrations_disabled"))
      end
    end

    it "fails if invite does not exist" do
      get "/invites/missing"
      expect(response.status).to eq(200)

      expect(response.body).to have_tag(:body, with: { class: "no-ember" })
      expect(response.body).to include(I18n.t("invite.not_found", base_url: Discourse.base_url))
    end

    it "fails if invite expired" do
      invite.update(expires_at: 1.day.ago)

      get "/invites/#{invite.invite_key}"
      expect(response.status).to eq(200)

      expect(response.body).to have_tag(:body, with: { class: "no-ember" })
      expect(response.body).to include(I18n.t("invite.expired", base_url: Discourse.base_url))
    end

    it "does not store the invite key in the server session" do
      get "/invites/#{invite.invite_key}"
      expect(response.status).to eq(200)
      expect(server_session[SessionController::DISCOURSE_CONNECT_INVITE_KEY]).to be_nil
    end

    it "returns error if invite has already been redeemed" do
      expect(invite.redeem).not_to eq(nil)

      get "/invites/#{invite.invite_key}"
      expect(response.status).to eq(200)

      expect(response.body).to have_tag(:body, with: { class: "no-ember" })
      expect(response.body).to include(
        I18n.t(
          "invite.not_found_template",
          site_name: SiteSetting.title,
          base_url: Discourse.base_url,
        ),
      )

      invite.update!(email: nil) # convert to email invite

      get "/invites/#{invite.invite_key}"
      expect(response.status).to eq(200)

      expect(response.body).to have_tag(:body, with: { class: "no-ember" })
      expect(response.body).to include(
        I18n.t(
          "invite.not_found_template_link",
          site_name: SiteSetting.title,
          base_url: Discourse.base_url,
        ),
      )
    end
  end

  describe "#sso" do
    fab!(:invite)

    before do
      SiteSetting.discourse_connect_url = "http://example.com/discourse_sso"
      SiteSetting.discourse_connect_secret = "shjkfdhsfkjh"
      SiteSetting.enable_discourse_connect = true
    end

    it "stores the invite key in the server session and redirects to the SSO flow" do
      post "/invites/#{invite.invite_key}/sso"

      expect(response).to redirect_to("/session/sso")
      expect(server_session[SessionController::DISCOURSE_CONNECT_INVITE_KEY]).to eq(
        invite.invite_key,
      )
    end

    it "does not store the invite key when the invite is not redeemable" do
      invite.update!(expires_at: 1.day.ago)

      post "/invites/#{invite.invite_key}/sso"

      expect(response).to redirect_to("/invites/#{invite.invite_key}")
      expect(server_session[SessionController::DISCOURSE_CONNECT_INVITE_KEY]).to be_nil
    end

    it "does not store the invite key when the invite does not exist" do
      post "/invites/missing/sso"

      expect(response.status).to eq(404)
      expect(server_session[SessionController::DISCOURSE_CONNECT_INVITE_KEY]).to be_nil
    end

    it "is not available when DiscourseConnect is disabled" do
      SiteSetting.enable_discourse_connect = false

      post "/invites/#{invite.invite_key}/sso"

      expect(response.status).to eq(404)
      expect(server_session[SessionController::DISCOURSE_CONNECT_INVITE_KEY]).to be_nil
    end

    it "does not store the invite key when new registrations are disabled" do
      SiteSetting.allow_new_registrations = false

      get "/invites/#{invite.invite_key}"
      expect(response.status).to eq(200)
      expect(response.body).to have_tag(:body, with: { class: "no-ember" })
      expect(response.body).to include(I18n.t("login.new_registrations_disabled"))

      post "/invites/#{invite.invite_key}/sso"
      expect(response.status).to eq(200)
      expect(response.body).to have_tag(:body, with: { class: "no-ember" })
      expect(response.body).to include(I18n.t("login.new_registrations_disabled"))
      expect(server_session[SessionController::DISCOURSE_CONNECT_INVITE_KEY]).to be_nil
    end

    it "is rate limited" do
      RateLimiter.any_instance.expects(:performed!).raises(RateLimiter::LimitExceeded.new(60))

      post "/invites/#{invite.invite_key}/sso"

      expect(response.status).to eq(429)
      expect(server_session[SessionController::DISCOURSE_CONNECT_INVITE_KEY]).to be_nil
    end

    context "with forgery protection enabled" do
      before { ActionController::Base.allow_forgery_protection = true }
      after { ActionController::Base.allow_forgery_protection = false }

      it "requires a CSRF token" do
        post "/invites/#{invite.invite_key}/sso"

        expect(response.status).to eq(403)
        expect(server_session[SessionController::DISCOURSE_CONNECT_INVITE_KEY]).to be_nil
      end
    end
  end

  describe "#create" do
    it "requires to be logged in" do
      post "/invites.json", params: { email: "test@example.com" }
      expect(response.status).to eq(403)
    end

    context "while logged in" do
      before { sign_in(user) }

      it "fails if you cannot invite to the forum" do
        sign_in(Fabricate(:user))

        post "/invites.json", params: { email: "test@example.com" }
        expect(response).to be_forbidden
      end
    end

    context "with invite to topic" do
      fab!(:topic)

      it "enqueues an email invitation to the topic" do
        sign_in(user)

        post "/invites.json",
             params: {
               email: "test@example.com",
               topic_id: topic.id,
               invite_to_topic: true,
             }
        expect(response.status).to eq(200)
        expect(Jobs::InviteEmail.jobs.first["args"].first["invite_to_topic"]).to be_truthy
      end

      it "sends a forum invitation when topic access is revoked before delivery" do
        sign_in(user)

        post "/invites.json",
             params: {
               email: "test@example.com",
               topic_id: topic.id,
               invite_to_topic: true,
             }

        expect(response.status).to eq(200)
        invite = Invite.find(response.parsed_body["id"])
        expect(invite.topics).to contain_exactly(topic)

        topic.update!(
          category: Fabricate(:private_category, group: Fabricate(:group)),
          title: "Restricted updated topic title",
          excerpt: "Restricted updated topic excerpt",
        )
        expect(user.guardian.can_see?(topic.reload)).to eq(false)

        job_args = Jobs::InviteEmail.jobs.last["args"].first.symbolize_keys
        expect { Jobs::InviteEmail.new.execute(job_args) }.to change {
          ActionMailer::Base.deliveries.size
        }.by(1)

        message = ActionMailer::Base.deliveries.last
        expect(message.to).to eq([invite.email])
        expect(message.subject).not_to include(topic.title)
        expect(message.body.decoded).not_to include(topic.title, topic.excerpt)
        expect(message.body.decoded).to include(invite.invite_key)
      end

      it "fails when topic_id is invalid" do
        sign_in(user)

        post "/invites.json", params: { email: "test@example.com", topic_id: -9999 }
        expect(response.status).to eq(400)
      end

      context "when topic is private" do
        fab!(:group)

        fab!(:secured_category) do
          category = Fabricate(:category)
          category.permissions = { group.name => :full }
          category.save!
          category
        end

        fab!(:topic) { Fabricate(:topic, category: secured_category) }

        it "does not work and returns a list of required groups" do
          sign_in(admin)

          post "/invites.json", params: { email: "test@example.com", topic_id: topic.id }
          expect(response.status).to eq(422)
          expect(response.parsed_body["errors"]).to contain_exactly(
            I18n.t("invite.requires_groups", groups: group.name),
          )
        end

        it "does not work if user cannot edit groups" do
          group.add(user)
          sign_in(user)

          post "/invites.json", params: { email: "test@example.com", topic_id: topic.id }
          expect(response.status).to eq(403)
        end
      end
    end

    context "with invite to group" do
      fab!(:group)

      it "works for admins" do
        sign_in(admin)

        post "/invites.json", params: { email: "test@example.com", group_ids: [group.id] }
        expect(response.status).to eq(200)
        expect(Invite.find_by(email: "test@example.com").invited_groups.count).to eq(1)
      end

      it "works for group owners" do
        sign_in(user)
        group.add_owner(user)

        post "/invites.json", params: { email: "test@example.com", group_ids: [group.id] }
        expect(response.status).to eq(200)
        expect(Invite.find_by(email: "test@example.com").invited_groups.count).to eq(1)
      end

      it "works with multiple groups" do
        sign_in(admin)
        group2 = Fabricate(:group)

        post "/invites.json",
             params: {
               email: "test@example.com",
               group_names: "#{group.name},#{group2.name}",
             }
        expect(response.status).to eq(200)
        expect(Invite.find_by(email: "test@example.com").invited_groups.count).to eq(2)
      end

      it "fails for group members" do
        sign_in(user)
        group.add(user)

        post "/invites.json", params: { email: "test@example.com", group_ids: [group.id] }
        expect(response.status).to eq(403)
      end

      it "fails for other users" do
        sign_in(user)

        post "/invites.json", params: { email: "test@example.com", group_ids: [group.id] }
        expect(response.status).to eq(403)
      end

      it "fails to invite new user to a group-private topic" do
        sign_in(user)
        private_category = Fabricate(:private_category, group: group)
        group_private_topic = Fabricate(:topic, category: private_category)

        post "/invites.json",
             params: {
               email: "test@example.com",
               topic_id: group_private_topic.id,
             }
        expect(response.status).to eq(403)
      end
    end

    context "with email invite" do
      subject(:create_invite) { post "/invites.json", params: params }

      let(:params) { { email: email } }
      let(:email) { "test@example.com" }

      before { sign_in(user) }

      context "when doing successive calls" do
        let(:invite) { Invite.last }

        it "creates invite once and updates it after" do
          create_invite
          expect(response).to have_http_status :ok
          expect(Jobs::InviteEmail.jobs.size).to eq(1)

          create_invite
          expect(response).to have_http_status :ok
          expect(response.parsed_body["id"]).to eq(invite.id)
        end
      end

      context 'when "skip_email" parameter is provided' do
        before { params[:skip_email] = true }

        it "accepts the parameter" do
          create_invite
          expect(response).to have_http_status :ok
          expect(Jobs::InviteEmail.jobs.size).to eq(0)
        end
      end

      context "when allow_email_invites is disabled" do
        before { SiteSetting.allow_email_invites = false }

        it "does not send invite email even without skip_email param" do
          create_invite
          expect(response).to have_http_status :ok
          expect(Jobs::InviteEmail.jobs.size).to eq(0)
        end
      end

      context "when validations fail" do
        let(:email) { "test@mailinator.com" }

        it "returns validation errors for a blocked email domain" do
          create_invite
          expect(response).to have_http_status :unprocessable_entity
          expect(response.parsed_body["errors"]).to be_present
        end
      end

      context "when email address is too long" do
        let(:email) { "a" * 495 + "@example.com" }

        it "returns a validation error for an excessively long email address" do
          create_invite
          expect(response).to have_http_status :unprocessable_entity
          expect(response.parsed_body["errors"]).to be_present
          error_message = response.parsed_body["errors"].first
          expect(error_message).to eq("#{email} isn't a valid email address.")
        end
      end

      context "when providing an email belonging to an existing user" do
        let(:email) { user.email }

        before { SiteSetting.hide_email_address_taken = hide_email_address_taken }

        context 'when "hide_email_address_taken" setting is disabled' do
          let(:hide_email_address_taken) { false }

          it "returns an error" do
            create_invite
            expect(response).to have_http_status :unprocessable_entity
            expect(body).to match(/no need to invite/)
          end
        end

        context 'when "hide_email_address_taken" setting is enabled' do
          let(:hide_email_address_taken) { true }

          it "doesn’t inform the user" do
            create_invite
            expect(response).to have_http_status :unprocessable_entity
            expect(body).to match(/There was a problem with your request./)
          end
        end
      end
    end

    context "with domain invite" do
      it "creates a domain invitation" do
        sign_in(admin)

        post "/invites.json", params: { domain: "example.com" }
        expect(response).to have_http_status :ok
      end

      it "fails when domain is invalid" do
        sign_in(admin)

        post "/invites.json", params: { domain: "example" }

        expect(response).to have_http_status :unprocessable_entity

        error_message = response.parsed_body["errors"].first
        expect(error_message).to eq(I18n.t("invite.domain_not_allowed_admin"))
      end

      it "fails when domain is too long" do
        sign_in(admin)

        post "/invites.json", params: { domain: "a" * 500 + ".ca" }
        expect(response).to have_http_status :unprocessable_entity

        error_message = response.parsed_body["errors"].first
        expect(error_message).to eq("Domain is too long (maximum is 500 characters)")
      end

      it "fails when custom message is too long" do
        sign_in(admin)

        post "/invites.json", params: { custom_message: "b" * 1001, domain: "example.com" }
        expect(response).to have_http_status :unprocessable_entity

        error_message = response.parsed_body["errors"].first
        expect(error_message).to eq("Custom message is too long (maximum is 1000 characters)")
      end
    end

    context "with admin invite confirmation enabled" do
      fab!(:inviter) { Fabricate(:admin, password: "secure-inviter-password") }

      before do
        freeze_time
        SiteSetting.admin_confirm_admin_invite_improvements = true
        SiteSetting.allow_email_invites = true
        Discourse.stubs(:site_creation_date).returns(14.days.ago)
        sign_in(inviter)
      end

      it "requires a fresh confirmation bound to each invite after the trial" do
        invite_params = { email: "future-admin@example.com", is_admin: "true" }

        post "/u/confirm-session.json", params: { password: "secure-inviter-password" }
        expect(response.parsed_body["success"]).to eq("OK")

        expect { post "/invites.json", params: invite_params }.not_to change(Invite, :count)
        expect(response).to have_http_status(:forbidden)
        expect(response.parsed_body.dig("methods", "password")).to eq(true)
        confirmation = response.parsed_body.fetch("admin_invite_confirmation")
        params_with_confirmation = invite_params.merge(admin_invite_confirmation: confirmation)

        post "/u/confirm-session.json",
             params: {
               password: "incorrect",
               origin: "/new-invite?admin_invite_confirmation=#{confirmation}",
             }
        expect(response.parsed_body["failed"]).to eq("FAILED")
        post "/invites.json", params: params_with_confirmation
        expect(response).to have_http_status(:forbidden)

        post "/u/confirm-session.json",
             params: {
               password: "secure-inviter-password",
               origin: "/new-invite?admin_invite_confirmation=#{confirmation}",
             }
        expect(response.parsed_body["success"]).to eq("OK")

        post "/invites.json", params: params_with_confirmation.merge(email: "other@example.com")
        expect(response).to have_http_status(:forbidden)

        expect { post "/invites.json", params: params_with_confirmation }.to change(
          Invite,
          :count,
        ).by(1)
        expect(response).to have_http_status(:ok)
        invite = Invite.find(response.parsed_body["id"])
        expect(invite.admin_confirmed_at).to eq_time(Time.current)
        expect(job_enqueued?(job: :invite_email, args: { invite_id: invite.id })).to eq(true)

        expect { post "/invites.json", params: params_with_confirmation }.not_to change(
          Invite,
          :count,
        )
        expect(response).to have_http_status(:forbidden)
      end

      it "reuses explicit confirmation for twelve hours during the trial" do
        Discourse.stubs(:site_creation_date).returns(2.days.ago)
        post "/u/confirm-session.json", params: { password: "secure-inviter-password" }
        expect(response.parsed_body["success"]).to eq("OK")

        freeze_time(11.hours.from_now)
        post "/invites.json", params: { is_admin: "true", skip_email: "true" }
        expect(response).to have_http_status(:ok)
        expect(response.parsed_body["link"]).to be_present

        freeze_time(1.hour.from_now)
        expect do
          post "/invites.json", params: { is_admin: "true", skip_email: "true" }
        end.not_to change(Invite, :count)
        expect(response).to have_http_status(:forbidden)
      end

      it "requires confirmation when the trial ends in the same browser session" do
        Discourse.stubs(:site_creation_date).returns(14.days.ago + 1.hour)
        post "/u/confirm-session.json", params: { password: "secure-inviter-password" }

        freeze_time(1.hour.from_now)
        post "/invites.json", params: { is_admin: "true", skip_email: "true" }
        expect(response).to have_http_status(:forbidden)
      end

      it "requires confirmation again in a new browser session" do
        Discourse.stubs(:site_creation_date).returns(2.days.ago)
        post "/u/confirm-session.json", params: { password: "secure-inviter-password" }
        sign_out
        sign_in(inviter)

        post "/invites.json", params: { is_admin: "true", skip_email: "true" }
        expect(response).to have_http_status(:forbidden)
      end

      it "creates a distinct link when reissuing an earlier invitation to the same address" do
        Discourse.stubs(:site_creation_date).returns(2.days.ago)
        previous = Fabricate(:invite, admin: true, invited_by: inviter, email: "admin@example.com")
        post "/u/confirm-session.json", params: { password: "secure-inviter-password" }

        post "/invites.json", params: { is_admin: "true", email: previous.email }
        expect(response).to have_http_status(:ok)
        expect(response.parsed_body["link"]).not_to eq(previous.link)
        expect(Invite.find_by(id: previous.id)).to be_nil
      end

      it "still lets admins send member and moderator invites without confirming" do
        post "/invites.json", params: { is_moderator: "true", skip_email: "true" }
        expect(response).to have_http_status(:ok)
        expect(response.parsed_body["grants_moderator"]).to eq(true)

        post "/invites.json", params: { skip_email: "true" }
        expect(response).to have_http_status(:ok)
        expect(response.parsed_body["grants_admin"]).to eq(false)
      end
    end

    context "with admin invite" do
      before { SiteSetting.enable_invite_modal_with_roles = true }

      it "creates a single-use admin invite" do
        sign_in(admin)

        post "/invites.json", params: { email: "test@example.com", is_admin: "true" }

        expect(response.status).to eq(200)
        expect(response.parsed_body["grants_admin"]).to eq(true)

        invite = Invite.last
        expect(invite.admin).to eq(true)
        expect(invite.email).to eq("test@example.com")
        expect(invite.max_redemptions_allowed).to eq(1)
      end

      it "ignores the max_redemptions_allowed parameter" do
        sign_in(admin)

        post "/invites.json",
             params: {
               email: "test@example.com",
               is_admin: "true",
               max_redemptions_allowed: 10,
             }

        expect(response.status).to eq(200)
        expect(Invite.last.max_redemptions_allowed).to eq(1)
      end

      it "fails for moderators and regular users" do
        sign_in(Fabricate(:moderator))
        post "/invites.json", params: { email: "test@example.com", is_admin: "true" }
        expect(response.status).to eq(403)

        sign_in(user)
        post "/invites.json", params: { email: "test@example.com", is_admin: "true" }
        expect(response.status).to eq(403)
      end

      it "creates a single-use admin invite link when no email is given" do
        sign_in(admin)

        post "/invites.json", params: { is_admin: "true", skip_email: "true" }

        expect(response.status).to eq(200)
        expect(response.parsed_body["grants_admin"]).to eq(true)

        invite = Invite.last
        expect(invite.admin).to eq(true)
        expect(invite.email).to eq(nil)
        expect(invite.max_redemptions_allowed).to eq(1)
      end

      it "creates an admin invite link restricted to a domain" do
        sign_in(admin)

        post "/invites.json",
             params: {
               is_admin: "true",
               skip_email: "true",
               domain: "example.com",
             }

        expect(response.status).to eq(200)

        invite = Invite.last
        expect(invite.admin).to eq(true)
        expect(invite.domain).to eq("example.com")
      end

      it "fails when combined with a topic or groups" do
        sign_in(admin)
        topic = Fabricate(:topic)
        group = Fabricate(:group)

        post "/invites.json",
             params: {
               email: "test@example.com",
               is_admin: "true",
               topic_id: topic.id,
             }
        expect(response.status).to eq(400)

        post "/invites.json",
             params: {
               email: "test@example.com",
               is_admin: "true",
               group_ids: [group.id],
             }
        expect(response.status).to eq(400)
      end

      it "cannot escalate an existing member invite to admin via #update" do
        sign_in(admin)
        invite = Fabricate(:invite, invited_by: admin, email: "member@example.com")

        put "/invites/#{invite.id}", params: { is_admin: "true", admin: "true" }

        expect(response.status).to eq(200)
        expect(invite.reload.admin).to eq(false)
      end

      it "does not create admin invites via bulk create" do
        sign_in(admin)

        post "/invites/create-multiple.json",
             params: {
               email: %w[bulk1@example.com bulk2@example.com],
               is_admin: "true",
             }

        expect(response.status).to eq(200)
        expect(Invite.where(email: %w[bulk1@example.com bulk2@example.com]).pluck(:admin)).to eq(
          [false, false],
        )
      end

      it "cannot add a topic or groups to an admin invite via #update" do
        sign_in(admin)
        topic = Fabricate(:topic)
        group = Fabricate(:group)

        post "/invites.json", params: { email: "test@example.com", is_admin: "true" }
        expect(response.status).to eq(200)
        invite = Invite.last

        put "/invites/#{invite.id}", params: { topic_id: topic.id }
        expect(response.status).to eq(400)

        put "/invites/#{invite.id}", params: { group_ids: [group.id] }
        expect(response.status).to eq(400)

        expect(invite.reload.topics).to be_empty
        expect(invite.groups).to be_empty
      end

      it "can convert an admin email invite into a domain-restricted link via #update" do
        sign_in(admin)

        post "/invites.json", params: { email: "test@example.com", is_admin: "true" }
        expect(response.status).to eq(200)
        invite = Invite.last

        put "/invites/#{invite.id}", params: { domain: "example.com" }

        expect(response.status).to eq(200)
        expect(invite.reload.email).to eq(nil)
        expect(invite.domain).to eq("example.com")
        expect(invite.admin).to eq(true)
      end

      it "cannot raise max_redemptions_allowed on an admin invite via #update" do
        sign_in(admin)

        post "/invites.json", params: { is_admin: "true", skip_email: "true" }
        expect(response.status).to eq(200)
        invite = Invite.last

        put "/invites/#{invite.id}", params: { max_redemptions_allowed: 10 }

        expect(response.status).to eq(422)
        expect(invite.reload.max_redemptions_allowed).to eq(1)
      end

      it "is rate limited" do
        sign_in(admin)
        RateLimiter.enable

        10.times do |i|
          post "/invites.json", params: { email: "test#{i}@example.com", is_admin: "true" }
          expect(response.status).to eq(200)
        end

        post "/invites.json", params: { email: "test-over@example.com", is_admin: "true" }
        expect(response.status).to eq(429)
      end
    end

    context "with moderator invite" do
      before { SiteSetting.enable_invite_modal_with_roles = true }

      it "creates a single-use moderator invite" do
        sign_in(admin)

        post "/invites.json", params: { email: "test@example.com", is_moderator: "true" }

        expect(response.status).to eq(200)
        expect(response.parsed_body["grants_moderator"]).to eq(true)
        expect(response.parsed_body["grants_admin"]).to eq(false)

        invite = Invite.last
        expect(invite.moderator).to eq(true)
        expect(invite.admin).to eq(false)
        expect(invite.email).to eq("test@example.com")
        expect(invite.max_redemptions_allowed).to eq(1)
      end

      it "fails for moderators and regular users" do
        sign_in(Fabricate(:moderator))
        post "/invites.json", params: { email: "test@example.com", is_moderator: "true" }
        expect(response.status).to eq(403)

        sign_in(user)
        post "/invites.json", params: { email: "test@example.com", is_moderator: "true" }
        expect(response.status).to eq(403)
      end

      it "creates a single-use moderator invite link when no email is given" do
        sign_in(admin)

        post "/invites.json", params: { is_moderator: "true", skip_email: "true" }

        expect(response.status).to eq(200)
        expect(response.parsed_body["grants_moderator"]).to eq(true)

        invite = Invite.last
        expect(invite.moderator).to eq(true)
        expect(invite.email).to eq(nil)
        expect(invite.max_redemptions_allowed).to eq(1)
      end

      it "fails when combined with a topic or groups" do
        sign_in(admin)
        topic = Fabricate(:topic)
        group = Fabricate(:group)

        post "/invites.json",
             params: {
               email: "test@example.com",
               is_moderator: "true",
               topic_id: topic.id,
             }
        expect(response.status).to eq(400)

        post "/invites.json",
             params: {
               email: "test@example.com",
               is_moderator: "true",
               group_ids: [group.id],
             }
        expect(response.status).to eq(400)
      end
    end

    context "with link invite" do
      it "creates a single-use link invitation without an email" do
        sign_in(admin)

        post "/invites.json"
        expect(response.status).to eq(200)
        expect(Invite.last.email).to eq(nil)
        expect(Invite.last.invited_by).to eq(admin)
        expect(Invite.last.max_redemptions_allowed).to eq(1)
      end

      it "fails if over invite_link_max_redemptions_limit" do
        sign_in(admin)

        post "/invites.json",
             params: {
               max_redemptions_allowed: SiteSetting.invite_link_max_redemptions_limit - 1,
             }
        expect(response.status).to eq(200)

        post "/invites.json",
             params: {
               max_redemptions_allowed: SiteSetting.invite_link_max_redemptions_limit + 1,
             }
        expect(response.status).to eq(422)
      end

      it "fails if over invite_link_max_redemptions_limit_users" do
        sign_in(user)

        post "/invites.json",
             params: {
               max_redemptions_allowed: SiteSetting.invite_link_max_redemptions_limit_users - 1,
             }
        expect(response.status).to eq(200)

        post "/invites.json",
             params: {
               max_redemptions_allowed: SiteSetting.invite_link_max_redemptions_limit_users + 1,
             }
        expect(response.status).to eq(422)
      end
    end
  end

  describe "#create-multiple" do
    it "requires to be logged in" do
      post "/invites/create-multiple.json",
           params: {
             email: %w[test@example.com test1@example.com],
           }
      expect(response.status).to eq(403)
      expect(response.parsed_body["error_type"]).to eq("not_logged_in")
    end

    it "fails if you are not admin" do
      sign_in(Fabricate(:user))
      post "/invites/create-multiple.json",
           params: {
             email: %w[test@example.com test1@example.com bademail],
           }
      expect(response.status).to eq(403)
    end

    it "creates multiple invites for multiple emails" do
      sign_in(admin)
      post "/invites/create-multiple.json",
           params: {
             email: %w[test@example.com test1@example.com bademail],
           }
      expect(response.status).to eq(200)
      json = JSON(response.body)
      expect(json["failed_invitations"].length).to eq(1)
      expect(json["successful_invitations"].length).to eq(2)
    end

    it "creates many invite codes with one request" do
      sign_in(admin)

      num_emails = 5

      post "/invites/create-multiple.json",
           params: {
             email: 1.upto(num_emails).map { |i| "test#{i}@example.com" },
           }

      expect(response.status).to eq(200)
      json = JSON(response.body)
      expect(json["failed_invitations"].length).to eq(0)
      expect(json["successful_invitations"].length).to eq(num_emails)
    end

    context "with invite to topic" do
      fab!(:topic)

      it "enqueues topic invitation emails through the multiple-invite endpoint" do
        sign_in(admin)

        post "/invites/create-multiple.json",
             params: {
               email: ["test@example.com"],
               topic_id: topic.id,
               invite_to_topic: true,
             }
        expect(response.status).to eq(200)
        expect(Jobs::InviteEmail.jobs.first["args"].first["invite_to_topic"]).to be_truthy
      end

      it "fails when topic_id is invalid" do
        sign_in(admin)

        post "/invites/create-multiple.json",
             params: {
               email: ["test@example.com"],
               topic_id: -9999,
             }
        expect(response.status).to eq(400)
      end
    end

    context "with invite to group" do
      fab!(:group)

      it "works for admins" do
        sign_in(admin)

        post "/invites/create-multiple.json",
             params: {
               email: ["test@example.com"],
               group_ids: [group.id],
             }
        expect(response.status).to eq(200)
        expect(Invite.find_by(email: "test@example.com").invited_groups.count).to eq(1)
      end

      it "works with multiple groups" do
        sign_in(admin)
        group2 = Fabricate(:group)

        post "/invites/create-multiple.json",
             params: {
               email: ["test@example.com"],
               group_names: "#{group.name},#{group2.name}",
             }
        expect(response.status).to eq(200)
        expect(Invite.find_by(email: "test@example.com").invited_groups.count).to eq(2)
      end
    end

    context "with email invite" do
      subject(:create_multiple_invites) { post "/invites/create-multiple.json", params: params }

      let(:params) { { email: [email] } }
      let(:email) { "test@example.com" }

      before { sign_in(admin) }

      context "when doing successive calls" do
        let(:invite) { Invite.last }

        it "creates invite once and updates it after" do
          create_multiple_invites
          expect(response).to have_http_status :ok
          expect(Jobs::InviteEmail.jobs.size).to eq(1)

          create_multiple_invites
          expect(response).to have_http_status :ok
          expect(response.parsed_body["successful_invitations"][0]["invite"]["id"]).to eq(invite.id)
        end
      end

      context 'when "skip_email" parameter is provided' do
        before { params[:skip_email] = true }

        it "accepts the parameter" do
          create_multiple_invites
          expect(response).to have_http_status :ok
          expect(Jobs::InviteEmail.jobs.size).to eq(0)
        end
      end

      context "when allow_email_invites is disabled" do
        before { SiteSetting.allow_email_invites = false }

        it "does not send invite emails even without skip_email param" do
          create_multiple_invites
          expect(response).to have_http_status :ok
          expect(Jobs::InviteEmail.jobs.size).to eq(0)
        end
      end
    end

    it "fails if asked to generate too many invites at once" do
      SiteSetting.max_api_invites = 3
      sign_in(admin)
      post "/invites/create-multiple.json",
           params: {
             email: %w[
               mail1@mailinator.com
               mail2@mailinator.com
               mail3@mailinator.com
               mail4@mailinator.com
             ],
           }

      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"][0]).to eq(
        I18n.t("invite.max_invite_emails_limit_exceeded", max: SiteSetting.max_api_invites),
      )
    end
  end

  describe "#retrieve" do
    it "requires to be logged in" do
      get "/invites/retrieve.json", params: { email: "test@example.com" }
      expect(response.status).to eq(403)
    end

    context "while logged in" do
      before { sign_in(user) }

      fab!(:invite) { Fabricate(:invite, invited_by: user, email: "test@example.com") }

      it "raises an error when the email is missing" do
        get "/invites/retrieve.json"
        expect(response.status).to eq(400)
      end

      it "raises an error when the email cannot be found" do
        get "/invites/retrieve.json", params: { email: "test2@example.com" }
        expect(response.status).to eq(400)
      end

      it "can retrieve the invite" do
        get "/invites/retrieve.json", params: { email: "test@example.com" }
        expect(response.status).to eq(200)
      end
    end
  end

  describe "#update" do
    fab!(:invite) { Fabricate(:invite, invited_by: admin, email: "test@example.com") }

    it "confirms a new recipient and rotates the admin invite link" do
      inviter = Fabricate(:admin, password: "secure-inviter-password")
      admin_invite =
        Fabricate(
          :invite,
          admin: true,
          invited_by: inviter,
          admin_confirmed_at: 1.day.ago,
          email: "old-recipient@example.com",
        )
      SiteSetting.admin_confirm_admin_invite_improvements = true
      Discourse.stubs(:site_creation_date).returns(15.days.ago)
      sign_in(inviter)
      invite_path = "/invites/#{admin_invite.id}.json"
      new_email = "new-recipient@example.com"
      old_key = admin_invite.invite_key

      put invite_path, params: { email: new_email }
      expect(response).to have_http_status(:forbidden)
      expect(admin_invite.reload.email).to eq("old-recipient@example.com")
      confirmation = response.parsed_body.fetch("admin_invite_confirmation")

      post "/u/confirm-session.json",
           params: {
             password: "secure-inviter-password",
             origin: "/new-invite?admin_invite_confirmation=#{confirmation}",
           }
      put invite_path, params: { email: new_email, admin_invite_confirmation: confirmation }

      expect(response).to have_http_status(:ok)
      expect(admin_invite.reload.email).to eq(new_email)
      expect(admin_invite.invite_key).not_to eq(old_key)
    end

    it "requires to be logged in" do
      put "/invites/#{invite.id}.json", params: { email: "test2@example.com" }
      expect(response.status).to eq(403)
      expect(response.parsed_body["error_type"]).to eq("not_logged_in")
    end

    context "while logged in" do
      before { sign_in(admin) }

      it "resends invite email if updating email address" do
        put "/invites/#{invite.id}", params: { email: "test2@example.com" }
        expect(response.status).to eq(200)
        expect(Jobs::InviteEmail.jobs.size).to eq(1)
      end

      it "does not resend invite email if skip_email if updating email address" do
        put "/invites/#{invite.id}", params: { email: "test2@example.com", skip_email: true }
        expect(response.status).to eq(200)
        expect(Jobs::InviteEmail.jobs.size).to eq(0)
      end

      it "does not resend invite email when updating other fields" do
        put "/invites/#{invite.id}",
            params: {
              custom_message: "new message",
              description: "new description",
            }
        expect(response.status).to eq(200)
        expect(invite.reload.custom_message).to eq("new message")
        expect(invite.reload.description).to eq("new description")
        expect(Jobs::InviteEmail.jobs.size).to eq(0)
      end

      it "cannot create duplicated invites" do
        Fabricate(:invite, invited_by: admin, email: "test2@example.com")

        put "/invites/#{invite.id}.json", params: { email: "test2@example.com" }
        expect(response.status).to eq(409)
      end

      describe "rate limiting" do
        before { RateLimiter.enable }

        it "can send invite email" do
          sign_in(user)

          invite = Fabricate(:invite, invited_by: user, email: "test@example.com")

          expect { put "/invites/#{invite.id}", params: { send_email: true } }.to change {
            RateLimiter.new(user, "resend-invite-per-hour", 10, 1.hour).remaining
          }.by(-1)
          expect(response.status).to eq(200)
          expect(Jobs::InviteEmail.jobs.size).to eq(1)
        end

        it "counts an email change towards max_invites_per_day" do
          SiteSetting.max_invites_per_day = 2
          sign_in(user)
          invite = Fabricate(:invite, invited_by: user, email: "first@example.com")

          put "/invites/#{invite.id}.json", params: { email: "second@example.com" }
          expect(response.status).to eq(200)

          put "/invites/#{invite.id}.json", params: { email: "third@example.com" }
          expect(response.status).to eq(429)
          expect(invite.reload.email).to eq("second@example.com")
          expect(Jobs::InviteEmail.jobs.size).to eq(1)
        end
      end

      context "when allow_email_invites is disabled" do
        before { SiteSetting.allow_email_invites = false }

        it "returns an error when trying to send email" do
          put "/invites/#{invite.id}", params: { send_email: true }
          expect(response.status).to eq(422)
          expect(response.parsed_body["errors"]).to include(I18n.t("invite.email_invites_disabled"))
        end
      end

      context "when providing an email belonging to an existing user" do
        subject(:update_invite) { put "/invites/#{invite.id}.json", params: { email: admin.email } }

        before { SiteSetting.hide_email_address_taken = hide_email_address_taken }

        context "when 'hide_email_address_taken' setting is disabled" do
          let(:hide_email_address_taken) { false }

          it "returns an error" do
            update_invite
            expect(response).to have_http_status :unprocessable_entity
            expect(body).to match(/no need to invite/)
          end
        end

        context "when 'hide_email_address_taken' setting is enabled" do
          let(:hide_email_address_taken) { true }

          it "doesn't inform the user" do
            update_invite
            expect(response).to have_http_status :unprocessable_entity
            expect(body).to match(/There was a problem with your request./)
          end
        end
      end

      context "when the invite was redeemed by another member" do
        fab!(:redeemer) { Fabricate(:user, email: "redeemer@example.com") }
        fab!(:link_invite) { Fabricate(:invite, invited_by: user, email: nil) }

        it "refuses to change the email to the redeemer's address" do
          sign_in(redeemer)
          put "/invites/show/#{link_invite.invite_key}.json"
          expect(response.status).to eq(200)

          sign_in(user)
          put "/invites/#{link_invite.id}.json", params: { email: redeemer.email }

          expect(response.status).to eq(422)
          expect(link_invite.reload.email).to be_blank
        end
      end

      context "when invite is linked to a PM topic the user no longer has access to" do
        it "returns an error when updating the email without providing topic_id" do
          sign_in(user)
          pm_topic = Fabricate(:private_message_topic, user: user)
          invite = Fabricate(:invite, invited_by: user, email: "original@example.com")
          TopicInvite.create!(invite: invite, topic: pm_topic)

          pm_topic.topic_allowed_users.where(user_id: user.id).destroy_all

          put "/invites/#{invite.id}.json", params: { email: "new-target@example.com" }
          expect(response.status).to eq(403)
        end
      end
    end
  end

  describe "#destroy" do
    it "requires to be logged in" do
      delete "/invites.json", params: { email: "test@example.com" }
      expect(response.status).to eq(403)
    end

    context "while logged in" do
      fab!(:invite) { Fabricate(:invite, invited_by: user) }

      before { sign_in(user) }

      it "raises an error when id is missing" do
        delete "/invites.json"
        expect(response.status).to eq(400)
      end

      it "raises an error when invite does not exist" do
        delete "/invites.json", params: { id: 848 }
        expect(response.status).to eq(400)
      end

      it "raises an error when invite is not created by user" do
        another_invite = Fabricate(:invite, email: "test2@example.com")

        delete "/invites.json", params: { id: another_invite.id }
        expect(response.status).to eq(403)
        expect(invite.reload.trashed?).to be_falsey
        expect(another_invite.reload.trashed?).to be_falsey
      end

      it "allows an admin to delete any invite" do
        user.update!(admin: true)
        another_invite = Fabricate(:invite, email: "test2@example.com")

        delete "/invites.json", params: { id: another_invite.id }
        expect(response.status).to eq(200)
        expect(another_invite.reload.trashed?).to be_truthy

        delete "/invites.json", params: { id: invite.id }
        expect(response.status).to eq(200)
        expect(invite.reload.trashed?).to be_truthy
      end

      it "destroys the invite" do
        delete "/invites.json", params: { id: invite.id }
        expect(response.status).to eq(200)
        expect(invite.reload.trashed?).to be_truthy
      end
    end
  end

  describe "#perform_accept_invitation" do
    # These cover the legacy invite flow, which the email code flow replaces
    # when enable_local_logins_via_code is on. Examples that exercise the code
    # flow enable it for themselves.
    before { SiteSetting.enable_local_logins_via_code = false }

    context "when anonymous invite acceptance uses email codes" do
      fab!(:invite)

      before { SiteSetting.enable_local_logins_via_code = true }

      it "accepts the legacy form when email login is disabled after enabling codes" do
        SiteSetting.enable_local_logins_via_email = false

        put "/invites/show/#{invite.invite_key}.json",
            params: {
              email_token: invite.email_token,
              password: "verystrongpassword",
            }

        expect(response.status).to eq(200)
        expect(invite.reload).to be_redeemed
        expect(session[:current_user_id]).to eq(User.find_by_email(invite.email).id)
      end

      it "does not allow the legacy password acceptance endpoint" do
        put "/invites/show/#{invite.invite_key}.json",
            params: {
              email_token: invite.email_token,
              password: "verystrongpassword",
            }

        expect(response.status).to eq(404)
        expect(invite.reload).not_to be_redeemed
        expect(User.find_by_email(invite.email)).to be_nil
      end
    end

    context "when redeeming an invite link with another user's pending PM invite email" do
      fab!(:inviter) { Fabricate(:user, trust_level: TrustLevel[2]) }
      fab!(:victim_pm) { Fabricate(:private_message_topic, user: inviter) }
      fab!(:pm_invite) { Fabricate(:invite, invited_by: inviter, email: "victim@example.com") }
      fab!(:invite_link) do
        Fabricate(
          :invite,
          invited_by: inviter,
          email: nil,
          max_redemptions_allowed: 10,
          expires_at: 1.month.from_now,
        )
      end

      before do
        TopicInvite.create!(invite: pm_invite, topic: victim_pm)
        Fabricate(:post, topic: victim_pm, user: inviter)
        UsersController.any_instance.stubs(:honeypot_value).returns(nil)
        UsersController.any_instance.stubs(:challenge_value).returns(nil)
      end

      it "does not grant the unverified new account access to the pending PM" do
        put "/invites/show/#{invite_link.invite_key}.json",
            params: {
              email: "victim@example.com",
              username: "attacker1",
              password: "verysecurepassword",
            }

        expect(response.status).to eq(200)

        attacker = User.find_by_email("victim@example.com")
        expect(attacker).to be_present
        expect(attacker.active).to eq(false)
        expect(TopicAllowedUser.exists?(user_id: attacker.id, topic_id: victim_pm.id)).to eq(false)

        put "/u/update-activation-email.json",
            params: {
              username: attacker.username,
              password: "verysecurepassword",
              email: "attacker@example.com",
            }
        expect(response.status).to eq(403)
        expect(attacker.reload.email).to eq(pm_invite.email)
        expect(attacker).not_to be_active
        expect(TopicAllowedUser.exists?(user: attacker, topic: victim_pm)).to eq(false)
      end

      it "completes the recorded PM grant when a general-link recipient verifies through password reset" do
        put "/invites/show/#{invite_link.invite_key}.json",
            params: {
              email: pm_invite.email,
              username: "invitee1",
              password: "verysecurepassword",
            }
        expect(response.status).to eq(200)
        invitee = User.find_by_email(pm_invite.email)
        expect(invitee).not_to be_active
        expect(invitee.invited_user.private_topic_grants_pending).to eq(false)
        expect(pm_invite.reload).to be_redeemable
        expect(TopicAllowedUser.exists?(user: invitee, topic: victim_pm)).to eq(false)

        post "/session/forgot_password.json", params: { login: invitee.email }
        expect(response.status).to eq(200)
        token = Jobs::CriticalUserEmail.jobs.last["args"].first["email_token"]
        put "/u/password-reset/#{token}.json", params: { password: "anothersecurepassword" }
        expect(response.status).to eq(200)
        expect(pm_invite.reload.invalidated_at).to be_present

        expect(invitee.reload).to be_active
        get "/t/#{victim_pm.id}.json"
        expect(response.status).to eq(200)
        expect(pm_invite.reload).to be_redeemed
      end
    end

    context "when redeeming an email-scoped PM invite" do
      fab!(:inviter) { Fabricate(:user, trust_level: TrustLevel[2]) }
      fab!(:invited_pm) { Fabricate(:private_message_topic, user: inviter) }
      fab!(:email_invite) do
        Fabricate(
          :invite,
          invited_by: inviter,
          email: "invitee@example.com",
          emailed_status: Invite.emailed_status_types[:sent],
        )
      end

      before do
        TopicInvite.create!(invite: email_invite, topic: invited_pm)
        Fabricate(:post, topic: invited_pm, user: inviter)
        UsersController.any_instance.stubs(:honeypot_value).returns(nil)
        UsersController.any_instance.stubs(:challenge_value).returns(nil)
      end

      it "completes PM grants when a passwordless invitee sets their password through the emailed instructions" do
        put "/invites/show/#{email_invite.invite_key}.json", params: { username: "invitee1" }
        expect(response.status).to eq(200)
        invitee = User.find_by_email(email_invite.email)
        expect(invitee).not_to be_active
        expect(invitee).not_to have_password
        expect(TopicAllowedUser.exists?(user: invitee, topic: invited_pm)).to eq(false)
        expect(Jobs::InvitePasswordInstructionsEmail.jobs.size).to eq(1)
        invite_notifications =
          invitee.notifications.where(
            notification_type: Notification.types[:invited_to_topic],
            topic: invited_pm,
          )
        expect(invite_notifications).to be_empty

        Jobs::InvitePasswordInstructionsEmail.new.execute(username: invitee.username)
        message = ActionMailer::Base.deliveries.last
        token = (message.html_part || message).body.decoded[%r{/u/password-reset/([a-f0-9]+)}, 1]
        expect(token).to be_present

        put "/u/password-reset/#{token}.json", params: { password: "verysecurepassword" }
        expect(response.status).to eq(200)
        expect(invitee.reload).to be_active
        expect(invitee.confirm_password?("verysecurepassword")).to eq(true)
        expect(email_invite.reload.invalidated_at).to be_present
        expect(invite_notifications.count).to eq(1)

        get "/t/#{invited_pm.id}.json"
        expect(response.status).to eq(200)
      end

      it "completes a consumed PM invite after email-link login without an invite token" do
        SiteSetting.enable_local_logins_via_email = true
        put "/invites/show/#{email_invite.invite_key}.json", params: { username: "invitee1" }
        expect(response.status).to eq(200)
        invitee = User.find_by_email(email_invite.email)
        expect(invitee).not_to be_active
        expect(email_invite.reload).to be_redeemed
        expect(TopicAllowedUser.exists?(user: invitee, topic: invited_pm)).to eq(false)

        post "/u/email-login.json", params: { login: invitee.email }
        expect(response.status).to eq(200)
        token = Jobs::CriticalUserEmail.jobs.last["args"].first["email_token"]
        post "/session/email-login/#{token}.json"
        expect(response.status).to eq(200)
        expect(invitee.reload).to be_active
        expect(session[:current_user_id]).to eq(invitee.id)

        get "/t/#{invited_pm.id}.json"
        expect(response.status).to eq(200)
      end

      it "completes the accepted PM invite without redeeming unrelated invites on signup confirmation" do
        group = Fabricate(:group)
        group_invite = Fabricate(:invite, email: email_invite.email, invited_by: admin)
        group_invite.groups << group
        staff_invite =
          Fabricate(:invite, email: email_invite.email, invited_by: admin, moderator: true)

        put "/invites/show/#{email_invite.invite_key}.json",
            params: {
              username: "invitee1",
              password: "verysecurepassword",
            }
        expect(response.status).to eq(200)
        invitee = User.find_by_email(email_invite.email)
        expect(invitee).not_to be_active
        expect(TopicAllowedUser.exists?(user: invitee, topic: invited_pm)).to eq(false)

        token = Jobs::CriticalUserEmail.jobs.last["args"].first["email_token"]
        put "/u/activate-account/#{token}.json"
        expect(response.status).to eq(200)
        expect(invitee.reload).to be_active
        expect(group.users.exists?(invitee.id)).to eq(false)
        expect(invitee).not_to be_moderator
        expect(group_invite.reload).to be_redeemable
        expect(staff_invite.reload).to be_redeemable

        get "/t/#{invited_pm.id}.json"
        expect(response.status).to eq(200)
      end

      it "completes PM grants after a password login attempt before email verification" do
        password = "verysecurepassword"
        put "/invites/show/#{email_invite.invite_key}.json",
            params: {
              username: "invitee1",
              password:,
            }
        expect(response.status).to eq(200)
        invitee = User.find_by_email(email_invite.email)
        token = Jobs::CriticalUserEmail.jobs.last["args"].first["email_token"]

        post "/session.json", params: { login: invitee.username, password: }
        expect(response.parsed_body["reason"]).to eq("not_activated")
        expect(session[:current_user_id]).to be_nil

        put "/u/activate-account/#{token}.json"
        expect(response.status).to eq(200)
        expect(invitee.reload).to be_active

        get "/t/#{invited_pm.id}.json"
        expect(response.status).to eq(200)

        sign_out
        expect { post "/session.json", params: { login: invitee.username, password: } }.to change {
          email_invite.reload.link_valid?
        }.from(true).to(false)
        expect(session[:current_user_id]).to eq(invitee.id)
      end

      it "rejects an activation email change and withholds PM access for an undelivered invite" do
        email_invite.update!(emailed_status: Invite.emailed_status_types[:not_required])

        put "/invites/show/#{email_invite.invite_key}.json",
            params: {
              username: "invitee1",
              password: "verysecurepassword",
            }
        expect(response.status).to eq(200)
        invitee = User.find_by_email(email_invite.email)

        put "/u/update-activation-email.json",
            params: {
              username: invitee.username,
              password: "verysecurepassword",
              email: "attacker@example.com",
            }
        expect(response.status).to eq(403)
        expect(invitee.reload.email).to eq(email_invite.email)
        expect(invitee).not_to be_active
        expect(TopicAllowedUser.exists?(user: invitee, topic: invited_pm)).to eq(false)
      end

      it "grants the verified new account access to the PM" do
        put "/invites/show/#{email_invite.invite_key}.json",
            params: {
              email_token: email_invite.email_token,
              username: "invitee1",
              password: "verysecurepassword",
            }

        expect(response.status).to eq(200)

        invitee = User.find_by_email("invitee@example.com")
        expect(invitee).to be_present
        expect(invitee.active).to eq(true)
        expect(TopicAllowedUser.exists?(user_id: invitee.id, topic_id: invited_pm.id)).to eq(true)
      end
    end

    context "with an invalid invite" do
      it "redirects to the root" do
        put "/invites/show/doesntexist.json"
        expect(response.status).to eq(404)
        expect(response.parsed_body["message"]).to eq(I18n.t("invite.not_found_json"))
        expect(session[:current_user_id]).to be_blank
      end
    end

    context "with a deleted invite" do
      fab!(:invite)

      before { invite.trash! }

      it "redirects to the root" do
        put "/invites/show/#{invite.invite_key}.json"
        expect(response.status).to eq(404)
        expect(response.parsed_body["message"]).to eq(I18n.t("invite.not_found_json"))
        expect(session[:current_user_id]).to be_blank
      end
    end

    context "with an expired invite" do
      fab!(:invite) { Fabricate(:invite, expires_at: 1.day.ago) }

      it "response is not successful" do
        put "/invites/show/#{invite.invite_key}.json"
        expect(response.status).to eq(404)
        expect(response.parsed_body["message"]).to eq(I18n.t("invite.not_found_json"))
        expect(session[:current_user_id]).to be_blank
      end
    end

    context "with an email invite" do
      let(:topic) { Fabricate(:topic) }
      let(:invite) { Invite.generate(topic.user, email: "iceking@adventuretime.ooo", topic: topic) }

      it "redeems the invite" do
        put "/invites/show/#{invite.invite_key}.json"
        expect(invite.reload.redeemed?).to be_truthy
      end

      it "logs in the user" do
        events =
          DiscourseEvent.track_events do
            put "/invites/show/#{invite.invite_key}.json",
                params: {
                  email_token: invite.email_token,
                }
          end

        expect(events.map { |event| event[:event_name] }).to include(
          :user_logged_in,
          :user_first_logged_in,
        )
        expect(response.status).to eq(200)
        expect(session[:current_user_id]).to eq(invite.invited_users.first.user_id)
        expect(invite.reload.redeemed?).to be_truthy
        user = User.find(invite.invited_users.first.user_id)
        expect(user.ip_address).to be_present
        expect(user.registration_ip_address).to be_present
      end

      it "redirects to the first topic the user was invited to" do
        put "/invites/show/#{invite.invite_key}.json", params: { email_token: invite.email_token }
        expect(response.status).to eq(200)
        expect(response.parsed_body["redirect_to"]).to eq(topic.relative_url)
        expect(
          Notification.where(
            notification_type: Notification.types[:invited_to_topic],
            topic: topic,
          ).count,
        ).to eq(1)
      end

      it "sets the timezone of the user in user_options" do
        put "/invites/show/#{invite.invite_key}.json", params: { timezone: "Australia/Melbourne" }
        expect(response.status).to eq(200)
        invite.reload
        user = User.find(invite.invited_users.first.user_id)
        expect(user.user_option.timezone).to eq("Australia/Melbourne")
      end

      it "does not log in the user if there are validation errors" do
        put "/invites/show/#{invite.invite_key}.json", params: { password: "password" }

        expect(response.status).to eq(412)
        expect(session[:current_user_id]).to eq(nil)
      end

      it "does not log in the user if they were not approved" do
        SiteSetting.must_approve_users = true

        put "/invites/show/#{invite.invite_key}.json",
            params: {
              password: SecureRandom.hex,
              email_token: invite.email_token,
            }

        expect(session[:current_user_id]).to eq(nil)
        expect(response.parsed_body["message"]).to eq(I18n.t("activation.approval_required"))
      end

      it "does not log in the user if they were not activated" do
        put "/invites/show/#{invite.invite_key}.json", params: { password: SecureRandom.hex }

        expect(session[:current_user_id]).to eq(nil)
        expect(response.parsed_body["message"]).to eq(I18n.t("invite.confirm_email"))
      end

      it "fails when local login is disabled and no external auth is configured" do
        SiteSetting.enable_local_logins = false

        put "/invites/show/#{invite.invite_key}.json"
        expect(response.status).to eq(404)
      end

      it "fails when discourse connect is enabled" do
        SiteSetting.discourse_connect_url = "https://example.com/sso"
        SiteSetting.discourse_connect_secret = "x" * 10
        SiteSetting.enable_discourse_connect = true

        put "/invites/show/#{invite.invite_key}.json"
        expect(response.status).to eq(404)
      end

      context "with OmniAuth provider" do
        fab!(:authenticated_email) { "test@example.com" }

        before do
          OmniAuth.config.test_mode = true

          OmniAuth.config.mock_auth[:google_oauth2] = OmniAuth::AuthHash.new(
            provider: "google_oauth2",
            uid: "12345",
            info: OmniAuth::AuthHash::InfoHash.new(email: authenticated_email, name: "First Last"),
            extra: {
              raw_info:
                OmniAuth::AuthHash.new(
                  email_verified: true,
                  email: authenticated_email,
                  family_name: "Last",
                  given_name: "First",
                  gender: "male",
                  name: "First Last",
                ),
            },
          )

          Rails.application.env_config["omniauth.auth"] = OmniAuth.config.mock_auth[:google_oauth2]
          enable_auth_provider(:google_oauth2)

          get "/auth/google_oauth2/callback.json"
          expect(response.status).to eq(302)
        end

        after do
          Rails.application.env_config["omniauth.auth"] = OmniAuth.config.mock_auth[
            :google_oauth2
          ] = nil
          OmniAuth.config.test_mode = false
        end

        it "associates the invited user with authenticator records" do
          SiteSetting.auth_overrides_name = true
          invite.update!(email: authenticated_email)

          expect {
            put "/invites/show/#{invite.invite_key}.json", params: { name: "somename" }
          }.to change { User.with_email(authenticated_email).exists? }.to(true)
          expect(response.status).to eq(200)

          user = User.find_by_email(authenticated_email)
          expect(user.name).to eq("First Last")
          expect(user.user_associated_accounts.first.provider_name).to eq("google_oauth2")
        end

        it "activates the OAuth recipient without accepting a separate group invite" do
          group = Fabricate(:group)
          group_invite = Fabricate(:invite, invited_by: admin, email: authenticated_email)
          group_invite.groups << group
          accepted_invite = Fabricate(:invite, email: authenticated_email)

          put "/invites/show/#{accepted_invite.invite_key}.json"

          expect(response.status).to eq(200)
          user = User.find_by_email(authenticated_email)
          expect(user).to be_active
          expect(accepted_invite.redeemed_by_user?(user)).to eq(true)
          expect(group.users.exists?(user.id)).to eq(false)
          expect(group_invite.redeemed_by_user?(user)).to eq(false)
        end

        it "grants PM access when the authenticator verifies the scoped address without an invite token" do
          invite.update!(email: authenticated_email)
          invite.invited_by.change_trust_level!(TrustLevel[2])
          topic = Fabricate(:private_message_topic, user: invite.invited_by)
          TopicInvite.create!(invite: invite, topic: topic)

          put "/invites/show/#{invite.invite_key}.json"

          expect(response.status).to eq(200)
          user = User.find_by_email(authenticated_email)
          expect(user).to be_active
          expect(TopicAllowedUser.exists?(user: user, topic: topic)).to eq(true)
        end

        it "grants PM access on OAuth general-link signup with an uppercase email address" do
          pm_invite = Fabricate(:invite, invited_by: admin, email: authenticated_email)
          topic = Fabricate(:private_message_topic, user: admin)
          pm_invite.topics << topic
          general_invite = Fabricate(:invite, email: nil)

          put "/invites/show/#{general_invite.invite_key}.json",
              params: {
                email: authenticated_email.upcase,
              }

          expect(response.status).to eq(200)
          user = User.find_by_email(authenticated_email)
          expect(user).to be_active
          expect(TopicAllowedUser.exists?(user: user, topic: topic)).to eq(true)
        end

        it "accepts external authentication when local logins are disabled after enabling codes" do
          SiteSetting.enable_local_logins_via_code = true
          SiteSetting.enable_local_logins = false
          invite.update!(email: authenticated_email)

          put "/invites/show/#{invite.invite_key}.json"
          expect(response.status).to eq(200)
        end

        it "returns the right response if authenticated email does not match invite email" do
          put "/invites/show/#{invite.invite_key}.json"
          expect(response.status).to eq(412)
        end
      end

      describe ".post_process_invite" do
        it "sends a welcome message if set" do
          SiteSetting.send_welcome_message = true
          user.send_welcome_message = true
          put "/invites/show/#{invite.invite_key}.json"
          expect(response.status).to eq(200)

          expect(Jobs::SendSystemMessage.jobs.size).to eq(1)
        end

        it "refreshes automatic groups if staff" do
          topic.user.grant_admin!
          invite.update!(moderator: true)

          put "/invites/show/#{invite.invite_key}.json"
          expect(response.status).to eq(200)

          expect(invite.invited_users.first.user.groups.pluck(:name)).to contain_exactly(
            "moderators",
            "staff",
          )
        end

        context "without password" do
          it "sends password reset email" do
            put "/invites/show/#{invite.invite_key}.json"
            expect(response.status).to eq(200)

            expect(Jobs::InvitePasswordInstructionsEmail.jobs.size).to eq(1)
            expect(Jobs::CriticalUserEmail.jobs.size).to eq(0)
          end
        end

        context "with password" do
          context "when user was invited via email" do
            before { invite.update_column(:emailed_status, Invite.emailed_status_types[:pending]) }

            it "does not send an activation email and activates the user" do
              expect do
                put "/invites/show/#{invite.invite_key}.json",
                    params: {
                      password: "verystrongpassword",
                      email_token: invite.email_token,
                    }
              end.to change { UserAuthToken.count }.by(1)

              expect(response.status).to eq(200)

              expect(Jobs::InvitePasswordInstructionsEmail.jobs.size).to eq(0)
              expect(Jobs::CriticalUserEmail.jobs.size).to eq(0)

              invited_user = User.find_by_email(invite.email)
              expect(invited_user.active).to eq(true)
              expect(invited_user.email_confirmed?).to eq(true)
            end

            it "does not activate user if email token is missing" do
              expect do
                put "/invites/show/#{invite.invite_key}.json",
                    params: {
                      password: "verystrongpassword",
                    }
              end.not_to change { UserAuthToken.count }

              expect(response.status).to eq(200)

              expect(Jobs::InvitePasswordInstructionsEmail.jobs.size).to eq(0)
              expect(Jobs::CriticalUserEmail.jobs.size).to eq(1)

              invited_user = User.find_by_email(invite.email)
              expect(invited_user.active).to eq(false)
              expect(invited_user.email_confirmed?).to eq(false)
            end
          end

          context "when user was invited via link" do
            before do
              invite.update_column(:emailed_status, Invite.emailed_status_types[:not_required])
            end

            it "sends an activation email and does not activate the user" do
              expect do
                put "/invites/show/#{invite.invite_key}.json",
                    params: {
                      password: "verystrongpassword",
                    }
              end.not_to change { UserAuthToken.count }

              expect(response.status).to eq(200)
              expect(response.parsed_body["message"]).to eq(I18n.t("invite.confirm_email"))

              invited_user = User.find_by_email(invite.email)
              expect(invited_user.active).to eq(false)
              expect(invited_user.email_confirmed?).to eq(false)

              expect(Jobs::InvitePasswordInstructionsEmail.jobs.size).to eq(0)
              expect(Jobs::CriticalUserEmail.jobs.size).to eq(1)

              tokens = EmailToken.where(user_id: invited_user.id, confirmed: false, expired: false)
              expect(tokens.size).to eq(1)

              job_args = Jobs::CriticalUserEmail.jobs.first["args"].first
              expect(job_args["type"]).to eq("signup")
              expect(job_args["user_id"]).to eq(invited_user.id)
              expect(EmailToken.hash_token(job_args["email_token"])).to eq(tokens.first.token_hash)
            end
          end
        end
      end
    end

    context "with user fields" do
      fab!(:invite)

      fab!(:dropdown_field) do
        Fabricate(:user_field, field_type: "dropdown", requirement: "optional").tap do |field|
          field.user_field_options.create!(value: "Engineering")
          field.user_field_options.create!(value: "Sales")
        end
      end

      fab!(:multiselect_field) do
        Fabricate(:user_field, field_type: "multiselect", requirement: "optional").tap do |field|
          field.user_field_options.create!(value: "Axe")
          field.user_field_options.create!(value: "Sword")
        end
      end

      it "ignores dropdown and multiselect values that are not configured options" do
        put "/invites/show/#{invite.invite_key}.json",
            params: {
              user_custom_fields: {
                dropdown_field.id.to_s => "Staff",
                multiselect_field.id.to_s => %w[Axe Juice Sword],
              },
            }

        expect(response.status).to eq(200)

        user_fields = User.find_by_email(invite.email).user_fields
        expect(user_fields[dropdown_field.id.to_s]).to be_nil
        expect(user_fields[multiselect_field.id.to_s]).to eq(%w[Axe Sword])
      end

      it "keeps dropdown and multiselect values that are configured options" do
        put "/invites/show/#{invite.invite_key}.json",
            params: {
              user_custom_fields: {
                dropdown_field.id.to_s => "Sales",
                multiselect_field.id.to_s => %w[Axe Sword],
              },
            }

        expect(response.status).to eq(200)

        user_fields = User.find_by_email(invite.email).user_fields
        expect(user_fields[dropdown_field.id.to_s]).to eq("Sales")
        expect(user_fields[multiselect_field.id.to_s]).to eq(%w[Axe Sword])
      end
    end

    context "with a domain invite" do
      fab!(:invite) do
        Fabricate(
          :invite,
          email: nil,
          emailed_status: Invite.emailed_status_types[:not_required],
          domain: "example.com",
        )
      end

      it "creates an user if email matches domain" do
        expect {
          put "/invites/show/#{invite.invite_key}.json",
              params: {
                email: "test@example.com",
                password: "verystrongpassword",
              }
        }.to change { User.count }

        expect(response.status).to eq(200)
        expect(response.parsed_body["message"]).to eq(I18n.t("invite.confirm_email"))
        expect(invite.reload.redemption_count).to eq(1)

        invited_user = User.find_by_email("test@example.com")
        expect(invited_user).to be_present
      end

      it "does not create an user if email does not match domain" do
        expect {
          put "/invites/show/#{invite.invite_key}.json",
              params: {
                email: "test@example2.com",
                password: "verystrongpassword",
              }
        }.not_to change { User.count }

        expect(response.status).to eq(412)
        expect(response.parsed_body["message"]).to eq(I18n.t("invite.domain_not_allowed"))
        expect(invite.reload.redemption_count).to eq(0)
      end
    end

    context "with an invite link" do
      fab!(:invite) do
        Fabricate(:invite, email: nil, emailed_status: Invite.emailed_status_types[:not_required])
      end

      it "does not create multiple users for a single use invite" do
        user_count = User.count

        2
          .times
          .map do
            Thread.new do
              put "/invites/show/#{invite.invite_key}.json",
                  params: {
                    email: "test@example.com",
                    password: "verystrongpassword",
                  }
            end
          end
          .each(&:join)

        expect(invite.reload.max_redemptions_allowed).to eq(1)
        expect(invite.reload.redemption_count).to eq(1)
        expect(User.count).to eq(user_count + 1)
      end

      it "does not grant a bounded invite after another request has consumed its capacity" do
        group = Fabricate(:group)
        invite.update!(invited_by: admin)
        InvitedGroup.create!(invite: invite, group: group)
        stale_invite = Invite.find(invite.id)

        put "/invites/show/#{invite.invite_key}.json",
            params: {
              email: "first@example.com",
              password: "verystrongpassword",
            }
        expect(response.status).to eq(200)
        expect(response.parsed_body["message"]).to eq(I18n.t("invite.confirm_email"))

        allow(Invite).to receive(:find_by).with(invite_key: invite.invite_key).and_return(
          stale_invite,
        )

        expect {
          put "/invites/show/#{invite.invite_key}.json",
              params: {
                email: "second@example.com",
                password: "verystrongpassword",
              }
        }.not_to change { User.count }

        expect(response.status).to eq(404)
        expect(response.parsed_body["message"]).to eq(I18n.t("invite.not_found_json"))
        expect(invite.reload.redemption_count).to eq(1)
        expect(invite.invited_users.count).to eq(1)
        expect(
          GroupUser.where(group: group, user_id: invite.invited_users.select(:user_id)).count,
        ).to eq(1)
      end

      it "sends an activation email and does not activate the user" do
        expect {
          put "/invites/show/#{invite.invite_key}.json",
              params: {
                email: "test@example.com",
                password: "verystrongpassword",
              }
        }.not_to change { UserAuthToken.count }

        expect(response.status).to eq(200)
        expect(response.parsed_body["message"]).to eq(I18n.t("invite.confirm_email"))
        expect(invite.reload.redemption_count).to eq(1)

        invited_user = User.find_by_email("test@example.com")
        expect(invited_user.active).to eq(false)
        expect(invited_user.email_confirmed?).to eq(false)

        expect(Jobs::InvitePasswordInstructionsEmail.jobs.size).to eq(0)
        expect(Jobs::CriticalUserEmail.jobs.size).to eq(1)

        tokens = EmailToken.where(user_id: invited_user.id, confirmed: false, expired: false)
        expect(tokens.size).to eq(1)

        job_args = Jobs::CriticalUserEmail.jobs.first["args"].first
        expect(job_args["type"]).to eq("signup")
        expect(job_args["user_id"]).to eq(invited_user.id)
        expect(EmailToken.hash_token(job_args["email_token"])).to eq(tokens.first.token_hash)
      end

      it "keeps the password when the same browser activates the account" do
        put "/invites/show/#{invite.invite_key}.json",
            params: {
              email: "test@example.com",
              password: "verystrongpassword",
            }
        UsersController.any_instance.stubs(:honeypot_or_challenge_fails?).returns(false)
        token = Jobs::CriticalUserEmail.jobs.last["args"].first["email_token"]

        put "/u/activate-account/#{token}.json"

        invited_user = User.find_by_email("test@example.com")
        expect(invited_user).to be_active
        expect(invited_user.confirm_password?("verystrongpassword")).to eq(true)
      end

      it "keeps a separate email invite redeemable after confirming a general-link signup" do
        pending_email_invite =
          Fabricate(:invite, invited_by: Fabricate(:user), email: "target@example.com")

        put "/invites/show/#{invite.invite_key}.json",
            params: {
              email: pending_email_invite.email,
              password: "verystrongpassword",
            }

        expect(response.status).to eq(200)
        expect(response.parsed_body["message"]).to eq(I18n.t("invite.confirm_email"))
        expect(invite.reload.redemption_count).to eq(1)
        invited_user = User.find_by_email(pending_email_invite.email)
        expect(invited_user).to be_present
        expect(Invite.exists?(pending_email_invite.id)).to eq(true)

        email_token = Jobs::CriticalUserEmail.jobs.first["args"].first["email_token"]
        expect(EmailToken.confirm(email_token, scope: EmailToken.scopes[:signup])).to eq(
          invited_user,
        )

        expect(invited_user.reload).to be_active
        expect(pending_email_invite.reload).to be_redeemable
      end

      it "does not automatically log in the user if their email matches an existing user's and shows an error" do
        Fabricate(:user, email: "test@example.com")
        put "/invites/show/#{invite.invite_key}.json",
            params: {
              email: "test@example.com",
              password: "verystrongpassword",
            }
        expect(session[:current_user_id]).to be_blank
        expect(response.status).to eq(412)
        expect(response.parsed_body["message"]).to include("Primary email has already been taken")
        expect(invite.reload.redemption_count).to eq(0)
      end

      it "does not automatically log in the user if their email matches an existing admin's and shows an error" do
        Fabricate(:admin, email: "test@example.com")
        put "/invites/show/#{invite.invite_key}.json",
            params: {
              email: "test@example.com",
              password: "verystrongpassword",
            }
        expect(session[:current_user_id]).to be_blank
        expect(response.status).to eq(412)
        expect(response.parsed_body["message"]).to include("Primary email has already been taken")
        expect(invite.reload.redemption_count).to eq(0)
      end
    end

    context "when new registrations are disabled" do
      fab!(:topic)
      fab!(:invite) { Invite.generate(topic.user, email: "test@example.com", topic: topic) }

      before { SiteSetting.allow_new_registrations = false }

      it "does not redeem the invite" do
        put "/invites/show/#{invite.invite_key}.json"
        expect(response.status).to eq(200)
        expect(invite.reload.invited_users).to be_blank
        expect(invite.redeemed?).to be_falsey
        expect(response.body).to include(I18n.t("login.new_registrations_disabled"))
      end

      context "when the user is already logged in" do
        fab!(:group)
        fab!(:invite) { Fabricate(:invite, email: nil, max_redemptions_allowed: 10) }

        before do
          group.add_owner(invite.invited_by)
          InvitedGroup.create!(invite: invite, group: group)
          sign_in(user)
        end

        it "redeems the invite and adds the existing user to the group" do
          put "/invites/show/#{invite.invite_key}.json", params: { id: invite.invite_key }
          expect(response.status).to eq(200)
          expect(response.parsed_body["message"]).to eq(I18n.t("invite.existing_user_success"))
          expect(invite.reload.invited_users.map(&:user)).to include(user)
          expect(user.reload.groups).to include(group)
        end
      end
    end

    context "when user is already logged in" do
      before { sign_in(user) }

      context "for an email invite" do
        fab!(:invite) { Fabricate(:invite, email: "test@example.com") }
        fab!(:user) { Fabricate(:user, email: "test@example.com") }
        fab!(:group)

        it "does not grant access to a private topic from an expired email invite" do
          expired_invite = Fabricate(:invite, email: "expired@example.com", expires_at: 1.day.ago)
          valid_invite = Fabricate(:invite, email: nil, max_redemptions_allowed: 10)
          redeeming_user = Fabricate(:user, email: expired_invite.email)
          expired_invite.invited_by.change_trust_level!(TrustLevel[2])
          Group.refresh_automatic_groups_for_user!(expired_invite.invited_by)
          private_topic = Fabricate(:private_message_topic, user: expired_invite.invited_by)
          private_post =
            Fabricate(
              :post,
              topic: private_topic,
              user: expired_invite.invited_by,
              raw: "private message content",
            )
          TopicInvite.create!(invite: expired_invite, topic: private_topic)
          expect(expired_invite).not_to be_redeemable
          expect(TopicAllowedUser.exists?(user: redeeming_user, topic: private_topic)).to eq(false)
          sign_in(redeeming_user)

          put "/invites/show/#{valid_invite.invite_key}.json",
              params: {
                id: valid_invite.invite_key,
              }

          expect(response.status).to eq(200)
          expect(response.parsed_body["message"]).to eq(I18n.t("invite.existing_user_success"))

          get "/t/#{private_topic.slug}/#{private_topic.id}.json"

          expect(response.status).to be_in([403, 404])
          expect(response.body).not_to include(private_post.raw)
          expect(TopicAllowedUser.exists?(user: redeeming_user, topic: private_topic)).to eq(false)
        end

        it "redeems the invitation and creates the invite accepted notification" do
          put "/invites/show/#{invite.invite_key}.json", params: { id: invite.invite_key }
          expect(response.status).to eq(200)
          expect(response.parsed_body["message"]).to eq(I18n.t("invite.existing_user_success"))
          invite.reload
          expect(invite.invited_users.first.user).to eq(user)
          expect(invite.redeemed?).to be_truthy
          expect(
            Notification.exists?(
              user: invite.invited_by,
              notification_type: Notification.types[:invitee_accepted],
            ),
          ).to eq(true)
        end

        it "redirects to the first topic the user was invited to and creates the topic notification" do
          topic = Fabricate(:topic)
          TopicInvite.create!(invite: invite, topic: topic)
          put "/invites/show/#{invite.invite_key}.json", params: { id: invite.invite_key }
          expect(response.status).to eq(200)
          expect(response.parsed_body["redirect_to"]).to eq(topic.relative_url)
          expect(
            Notification.where(
              notification_type: Notification.types[:invited_to_topic],
              topic: topic,
            ).count,
          ).to eq(1)
        end

        it "adds the user to the private topic" do
          Group.refresh_automatic_groups_for_user!(invite.invited_by)
          topic = Fabricate(:private_message_topic, user: invite.invited_by)
          TopicInvite.create!(invite: invite, topic: topic)
          put "/invites/show/#{invite.invite_key}.json", params: { id: invite.invite_key }
          expect(response.status).to eq(200)
          expect(response.parsed_body["redirect_to"]).to eq(topic.relative_url)
          expect(TopicAllowedUser.exists?(user: user, topic: topic)).to eq(true)
        end

        it "adds the user to the groups specified on the invite and allows them to access the secure topic" do
          group.add_owner(invite.invited_by)
          secured_category = Fabricate(:category)
          secured_category.permissions = { group.name => :full }
          secured_category.save!

          topic = Fabricate(:topic, category: secured_category)
          TopicInvite.create!(invite: invite, topic: topic)
          InvitedGroup.create!(invite: invite, group: group)

          put "/invites/show/#{invite.invite_key}.json", params: { id: invite.invite_key }
          expect(response.status).to eq(200)
          expect(response.parsed_body["message"]).to eq(I18n.t("invite.existing_user_success"))
          expect(response.parsed_body["redirect_to"]).to eq(topic.relative_url)
          invite.reload
          expect(invite.redeemed?).to be_truthy
          expect(user.reload.groups).to include(group)
          expect(
            Notification.where(
              notification_type: Notification.types[:invited_to_topic],
              topic: topic,
            ).count,
          ).to eq(1)
        end

        it "does not try to log in the user automatically" do
          expect do
            put "/invites/show/#{invite.invite_key}.json", params: { id: invite.invite_key }
          end.not_to change { UserAuthToken.count }
          expect(response.status).to eq(200)
          expect(response.parsed_body["message"]).to eq(I18n.t("invite.existing_user_success"))
        end

        it "errors if the user's email doesn't match the invite email" do
          user.update!(email: "blah@test.com")
          put "/invites/show/#{invite.invite_key}.json", params: { id: invite.invite_key }
          expect(response.status).to eq(412)
          expect(response.parsed_body["message"]).to eq(I18n.t("invite.not_matching_email"))
        end

        it "errors if the user's email domain doesn't match the invite domain" do
          user.update!(email: "blah@test.com")
          invite.update!(email: nil, domain: "example.com")
          put "/invites/show/#{invite.invite_key}.json", params: { id: invite.invite_key }
          expect(response.status).to eq(412)
          expect(response.parsed_body["message"]).to eq(I18n.t("invite.domain_not_allowed"))
        end
      end

      context "for an invite link" do
        fab!(:invite) { Fabricate(:invite, email: nil) }
        fab!(:user) { Fabricate(:user, email: "test@example.com") }
        fab!(:group)

        it "redeems the invitation and creates the invite accepted notification" do
          put "/invites/show/#{invite.invite_key}.json", params: { id: invite.invite_key }
          expect(response.status).to eq(200)
          expect(response.parsed_body["message"]).to eq(I18n.t("invite.existing_user_success"))
          invite.reload
          expect(invite.invited_users.first.user).to eq(user)
          expect(invite.redeemed?).to be_truthy
          expect(
            Notification.exists?(
              user: invite.invited_by,
              notification_type: Notification.types[:invitee_accepted],
            ),
          ).to eq(true)
        end

        it "redirects to the first topic the user was invited to and creates the topic notification" do
          topic = Fabricate(:topic)
          TopicInvite.create!(invite: invite, topic: topic)
          put "/invites/show/#{invite.invite_key}.json", params: { id: invite.invite_key }
          expect(response.status).to eq(200)
          expect(response.parsed_body["redirect_to"]).to eq(topic.relative_url)
          expect(
            Notification.where(
              notification_type: Notification.types[:invited_to_topic],
              topic: topic,
            ).count,
          ).to eq(1)
        end

        it "adds the user to the groups specified on the invite and allows them to access the secure topic" do
          group.add_owner(invite.invited_by)
          secured_category = Fabricate(:category)
          secured_category.permissions = { group.name => :full }
          secured_category.save!

          topic = Fabricate(:topic, category: secured_category)
          TopicInvite.create!(invite: invite, topic: topic)
          InvitedGroup.create!(invite: invite, group: group)

          put "/invites/show/#{invite.invite_key}.json", params: { id: invite.invite_key }
          expect(response.status).to eq(200)
          expect(response.parsed_body["message"]).to eq(I18n.t("invite.existing_user_success"))
          expect(response.parsed_body["redirect_to"]).to eq(topic.relative_url)
          invite.reload
          expect(invite.redeemed?).to be_truthy
          expect(user.reload.groups).to include(group)
          expect(
            Notification.where(
              notification_type: Notification.types[:invited_to_topic],
              topic: topic,
            ).count,
          ).to eq(1)
        end

        it "does not try to log in the user automatically" do
          expect do
            put "/invites/show/#{invite.invite_key}.json", params: { id: invite.invite_key }
          end.not_to change { UserAuthToken.count }
          expect(response.status).to eq(200)
          expect(response.parsed_body["message"]).to eq(I18n.t("invite.existing_user_success"))
        end
      end
    end

    context "with topic invites" do
      fab!(:invite) { Fabricate(:invite, email: "test@example.com") }

      fab!(:secured_category) do
        secured_category = Fabricate(:category)
        secured_category.permissions = { staff: :full }
        secured_category.save!
        secured_category
      end

      it "redirects user to topic if activated" do
        topic = Fabricate(:topic)
        TopicInvite.create!(invite: invite, topic: topic)

        put "/invites/show/#{invite.invite_key}.json", params: { email_token: invite.email_token }
        expect(response.parsed_body["redirect_to"]).to eq(topic.relative_url)
        expect(
          Notification.where(
            notification_type: Notification.types[:invited_to_topic],
            topic: topic,
          ).count,
        ).to eq(1)
      end

      it "sets destination_url cookie if user is not activated" do
        topic = Fabricate(:topic)
        TopicInvite.create!(invite: invite, topic: topic)

        put "/invites/show/#{invite.invite_key}.json"
        expect(cookies["destination_url"]).to eq(topic.relative_url)
        expect(
          Notification.where(
            notification_type: Notification.types[:invited_to_topic],
            topic: topic,
          ).count,
        ).to eq(1)
      end

      it "does not redirect user if they cannot see topic" do
        topic = Fabricate(:topic, category: secured_category)
        TopicInvite.create!(invite: invite, topic: topic)

        put "/invites/show/#{invite.invite_key}.json", params: { email_token: invite.email_token }
        expect(response.parsed_body["redirect_to"]).to eq("/")
        expect(
          Notification.where(
            notification_type: Notification.types[:invited_to_topic],
            topic: topic,
          ).count,
        ).to eq(0)
      end
    end

    context "with staged user" do
      fab!(:invite)
      fab!(:staged_user) { Fabricate(:user, staged: true, email: invite.email) }

      it "can keep the old username" do
        old_username = staged_user.username

        put "/invites/show/#{invite.invite_key}.json",
            params: {
              username: staged_user.username,
              password: "Password123456",
              email_token: invite.email_token,
            }

        expect(response.status).to eq(200)
        expect(invite.reload.redeemed?).to be_truthy
        user = invite.invited_users.first.user
        expect(user.username).to eq(old_username)
      end

      it "can change the username" do
        put "/invites/show/#{invite.invite_key}.json",
            params: {
              username: "new_username",
              password: "Password123456",
              email_token: invite.email_token,
            }

        expect(response.status).to eq(200)
        expect(invite.reload.redeemed?).to be_truthy
        user = invite.invited_users.first.user
        expect(user.username).to eq("new_username")
      end
    end
  end

  describe "#destroy_all_expired" do
    fab!(:admin)
    fab!(:user)
    fab!(:invite_1) { Fabricate(:invite, invited_by: user) }
    fab!(:invite_2) { Fabricate(:invite, invited_by: user) }
    fab!(:expired_invite) { Fabricate(:invite, invited_by: user, expires_at: 2.days.ago) }

    before { SiteSetting.invite_expiry_days = 1 }

    it "removes all expired invites sent by a user" do
      sign_in(admin)
      post "/invites/destroy-all-expired", params: { username: user.username }

      expect(response.status).to eq(200)
      expect(invite_1.reload.deleted_at).to eq(nil)
      expect(invite_2.reload.deleted_at).to eq(nil)
      expect(expired_invite.reload.deleted_at).to be_present
    end

    it "returns 403 for non-staff user" do
      sign_in(user)
      post "/invites/destroy-all-expired", params: { username: user.username }

      expect(response.status).to eq(403)
      expect(expired_invite.reload.deleted_at).to eq(nil)
    end

    it "does not allow a moderator to delete another user's expired invites" do
      moderator = Fabricate(:moderator)
      sign_in(moderator)
      post "/invites/destroy-all-expired", params: { username: user.username }

      expect(response.status).to eq(403)
      expect(expired_invite.reload.deleted_at).to eq(nil)
    end

    it "allows a moderator to delete their own expired invites" do
      moderator = Fabricate(:moderator)
      mod_expired_invite = Fabricate(:invite, invited_by: moderator, expires_at: 2.days.ago)
      sign_in(moderator)
      post "/invites/destroy-all-expired", params: { username: moderator.username }

      expect(response.status).to eq(200)
      expect(mod_expired_invite.reload.deleted_at).to be_present
    end
  end

  describe "#resend_invite" do
    it "requires to be logged in" do
      post "/invites/reinvite.json", params: { email: "first_name@example.com" }
      expect(response.status).to eq(403)
    end

    context "while logged in" do
      before { sign_in(user) }

      fab!(:invite) { Fabricate(:invite, invited_by: user) }
      fab!(:another_invite) { Fabricate(:invite, email: "last_name@example.com") }

      it "raises an error when the email is missing" do
        post "/invites/reinvite.json"
        expect(response.status).to eq(400)
      end

      it "raises an error when the email cannot be found" do
        post "/invites/reinvite.json", params: { email: "first_name@example.com" }
        expect(response.status).to eq(400)
      end

      it "raises an error when the invite is not yours" do
        post "/invites/reinvite.json", params: { email: another_invite.email }
        expect(response.status).to eq(400)
      end

      it "resends the invite" do
        post "/invites/reinvite.json", params: { email: invite.email }
        expect(response.status).to eq(200)
        expect(Jobs::InviteEmail.jobs.size).to eq(1)
      end

      it "returns an error when allow_email_invites is disabled" do
        SiteSetting.allow_email_invites = false
        post "/invites/reinvite.json", params: { email: invite.email }
        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to include(I18n.t("invite.email_invites_disabled"))
      end

      it "does not revive an expired invite when the user can no longer invite" do
        SiteSetting.invite_allowed_groups = Group::AUTO_GROUPS[:staff]
        invite.update_columns(expires_at: 1.day.ago)

        post "/invites/reinvite.json", params: { email: invite.email }

        expect(response.status).to eq(403)
        expect(invite.reload).not_to be_redeemable
        expect(Jobs::InviteEmail.jobs.size).to eq(0)
      end
    end
  end

  describe "#resend_all_invites" do
    let(:admin) { Fabricate(:admin) }

    before do
      SiteSetting.invite_expiry_days = 30
      RateLimiter.enable
    end

    it "resends all non-redeemed invites by a user" do
      freeze_time

      new_invite = Fabricate(:invite, invited_by: admin)
      expired_invite = Fabricate(:invite, invited_by: admin)
      expired_invite.update!(expires_at: 2.days.ago)
      redeemed_invite = Fabricate(:invite, invited_by: admin)
      Fabricate(:invited_user, invite: redeemed_invite, user: Fabricate(:user))
      redeemed_invite.update!(expires_at: 5.days.ago)

      sign_in(admin)
      post "/invites/reinvite-all"

      expect(response.status).to eq(200)
      expect(new_invite.reload.expires_at).to eq_time(30.days.from_now)
      expect(expired_invite.reload.expires_at).to eq_time(2.days.ago)
      expect(redeemed_invite.reload.expires_at).to eq_time(5.days.ago)
    end

    it "errors if admins try to exceed limit of one bulk invite per day" do
      sign_in(admin)
      start = Time.now

      freeze_time(start)
      post "/invites/reinvite-all"
      expect(response.parsed_body["errors"]).to_not be_present

      freeze_time(start + 10.minutes)
      post "/invites/reinvite-all"
      expect(response.parsed_body["errors"][0]).to eq(I18n.t("rate_limiter.slow_down"))
    end

    it "returns an error when allow_email_invites is disabled" do
      SiteSetting.allow_email_invites = false
      sign_in(admin)
      post "/invites/reinvite-all"
      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"]).to include(I18n.t("invite.email_invites_disabled"))
    end
  end

  describe "#upload_csv" do
    it "requires to be logged in" do
      post "/invites/upload_csv.json"
      expect(response.status).to eq(403)
    end

    context "while logged in" do
      let(:csv_file) { File.new("#{Rails.root.join("spec/fixtures/csv/discourse.csv")}") }
      let(:file) { Rack::Test::UploadedFile.new(File.open(csv_file)) }

      let(:csv_file_with_headers) do
        File.new("#{Rails.root.join("spec/fixtures/csv/discourse_headers.csv")}")
      end
      let(:file_with_headers) { Rack::Test::UploadedFile.new(File.open(csv_file_with_headers)) }
      let(:csv_file_with_locales) do
        File.new("#{Rails.root.join("spec/fixtures/csv/invites_with_locales.csv")}")
      end
      let(:file_with_locales) { Rack::Test::UploadedFile.new(File.open(csv_file_with_locales)) }
      let(:csv_file_with_malicious_headers) do
        File.new("#{Rails.root.join("spec/fixtures/csv/invite_malicious_headers.csv")}")
      end
      let(:file_with_malicious_headers) do
        Rack::Test::UploadedFile.new(File.open(csv_file_with_malicious_headers))
      end
      let(:csv_file_with_valid_and_invalid_headers) do
        File.new("#{Rails.root.join("spec/fixtures/csv/invite_valid_and_invalid_headers.csv")}")
      end
      let(:file_with_valid_and_invalid_headers) do
        Rack::Test::UploadedFile.new(File.open(csv_file_with_valid_and_invalid_headers))
      end

      it "fails if you cannot bulk invite to the forum" do
        sign_in(Fabricate(:user))
        post "/invites/upload_csv.json", params: { file: file, name: "discourse.csv" }
        expect(response.status).to eq(403)
      end

      it "allows admin to bulk invite" do
        sign_in(admin)
        post "/invites/upload_csv.json", params: { file: file, name: "discourse.csv" }
        expect(response.status).to eq(200)
        expect(Jobs::BulkInvite.jobs.size).to eq(1)
      end

      it "allows admin to bulk invite when DiscourseConnect enabled" do
        SiteSetting.discourse_connect_url = "https://example.com"
        SiteSetting.discourse_connect_secret = "x" * 10
        SiteSetting.enable_discourse_connect = true

        sign_in(admin)
        post "/invites/upload_csv.json", params: { file: file, name: "discourse.csv" }
        expect(response.status).to eq(200)
        expect(Jobs::BulkInvite.jobs.size).to eq(1)
      end

      it "sends limited invites at a time" do
        SiteSetting.max_bulk_invites = 3
        sign_in(admin)
        post "/invites/upload_csv.json", params: { file: file, name: "discourse.csv" }

        expect(response.status).to eq(422)
        expect(Jobs::BulkInvite.jobs.size).to eq(1)
        expect(response.parsed_body["errors"][0]).to eq(
          I18n.t("bulk_invite.max_rows", max_bulk_invites: SiteSetting.max_bulk_invites),
        )
      end

      it "can import user fields" do
        Jobs.run_immediately!
        user_field = Fabricate(:user_field, name: "location")
        Fabricate(:group, name: "discourse")
        Fabricate(:group, name: "ubuntu")

        sign_in(admin)

        post "/invites/upload_csv.json",
             params: {
               file: file_with_headers,
               name: "discourse_headers.csv",
             }
        expect(response.status).to eq(200)

        user = User.where(staged: true).find_by_email("test@example.com")
        expect(user.user_fields[user_field.id.to_s]).to eq("usa")

        user2 = User.where(staged: true).find_by_email("test2@example.com")
        expect(user2.user_fields[user_field.id.to_s]).to eq("europe")
      end

      it "can pre-set user locales" do
        Jobs.run_immediately!
        sign_in(admin)

        post "/invites/upload_csv.json",
             params: {
               file: file_with_locales,
               name: "discourse_headers.csv",
             }
        expect(response.status).to eq(200)

        user = User.where(staged: true).find_by_email("test@example.com")
        expect(user.locale).to eq("de")

        user2 = User.where(staged: true).find_by_email("test2@example.com")
        expect(user2.locale).to eq("pl_PL")
      end

      it "strips arbitrary CSV header columns that are not allowed" do
        sign_in(admin)

        post "/invites/upload_csv.json",
             params: {
               file: file_with_malicious_headers,
               name: "malicious.csv",
             }

        expect(response.status).to eq(200)
        expect(Jobs::BulkInvite.jobs.size).to eq(1)

        job_args = Jobs::BulkInvite.jobs.first["args"].first
        invites = job_args["invites"]

        invites.each do |invite|
          expect(invite.keys).not_to include("admin", "moderator", "trust_level")
        end

        expect(invites.first).to eq({ "email" => "test@example.com", "groups" => "discourse" })
        expect(invites.second).to eq({ "email" => "test2@example.com" })
      end

      it "allows valid user field names in CSV headers while stripping others" do
        Fabricate(:user_field, name: "location")
        sign_in(admin)

        post "/invites/upload_csv.json",
             params: {
               file: file_with_valid_and_invalid_headers,
               name: "test.csv",
             }

        expect(response.status).to eq(200)

        job_args = Jobs::BulkInvite.jobs.first["args"].first
        invites = job_args["invites"]

        expect(invites.first).to eq({ "email" => "test@example.com", "location" => "usa" })
      end

      describe "invite_bulk_csv_custom_error modifier" do
        let!(:plugin) { Plugin::Instance.new }
        let!(:modifier) { :invite_bulk_csv_custom_error }
        let!(:block) { Proc.new { "Custom error message" } }

        before { DiscoursePluginRegistry.register_modifier(plugin, modifier, &block) }
        after { DiscoursePluginRegistry.unregister_modifier(plugin, modifier, &block) }

        it "applies custom errors" do
          sign_in(admin)

          post "/invites/upload_csv.json", params: { file: file, name: "discourse.csv" }

          expect(response.status).to eq(422)
          expect(response.parsed_body["errors"]).to include("Custom error message")
        end
      end
    end
  end
end
