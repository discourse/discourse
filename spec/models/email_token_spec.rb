# frozen_string_literal: true

RSpec.describe EmailToken do
  it { is_expected.to validate_presence_of :user_id }
  it { is_expected.to validate_presence_of :email }
  it { is_expected.to belong_to :user }

  describe "#create" do
    fab!(:user) { Fabricate(:user, active: false) }
    let!(:original_token) { user.email_tokens.first }
    let!(:email_token) { Fabricate(:email_token, user: user, email: "bubblegum@adventuretime.ooo") }

    it "creates the email token" do
      expect(email_token).to be_present
    end

    it "downcases the email address" do
      token = Fabricate(:email_token, user: user, email: "UpperCaseSoWoW@GMail.com")
      expect(token.email).to eq "uppercasesowow@gmail.com"
    end

    it "is valid" do
      expect(email_token).to be_valid
    end

    it "has a token" do
      expect(email_token.token).to be_present
    end

    it "is not confirmed" do
      expect(email_token).to_not be_confirmed
    end

    it "is not expired" do
      expect(email_token).to_not be_expired
    end

    it "marks the older token as expired" do
      original_token.reload
      expect(original_token).to be_expired
    end
  end

  describe "#confirm" do
    fab!(:user) { Fabricate(:user, active: false) }
    let!(:email_token) { Fabricate(:email_token, user: user) }

    it "returns nil with a nil token" do
      expect(EmailToken.confirm(nil)).to be_blank
    end

    it "returns nil with an invalid token" do
      expect(EmailToken.confirm("random token")).to be_blank
    end

    it "preserves unrelated group and moderator invites on password reset and email login" do
      email = "recipient@example.com"
      inviter = Fabricate(:admin)
      group = Fabricate(:group)
      group_invite = Fabricate(:invite, email: email, invited_by: inviter)
      group_invite.groups << group
      moderator_invite = Fabricate(:invite, email: email, invited_by: inviter, moderator: true)
      invitee = Fabricate(:user, email: email)
      Fabricate(:invited_user, user: invitee, invite: Fabricate(:invite, email: nil))

      %i[password_reset email_login].each do |scope|
        token = Fabricate(:email_token, user: invitee, scope: EmailToken.scopes[scope])

        expect(EmailToken.confirm(token.token, scope: EmailToken.scopes[scope])).to eq(invitee)

        expect(group.users.exists?(invitee.id)).to eq(false)
        expect(invitee.reload).not_to be_moderator
        expect(group_invite.reload).to be_redeemable
        expect(moderator_invite.reload).to be_redeemable
      end
    end

    it "grants all pending PM invites after a general-link recipient confirms their email" do
      recipient_email = "recipient@example.com"
      Fabricate(:invite, email: recipient_email, expires_at: 1.day.ago)
      pm_invites =
        2.times.map do
          inviter = Fabricate(:user, trust_level: TrustLevel[2])
          invite = Fabricate(:invite, email: recipient_email, invited_by: inviter)
          invite.topic_invites.create!(topic: Fabricate(:private_message_topic, user: inviter))
          invite
        end
      topics = pm_invites.flat_map(&:topics)
      general_invite = Fabricate(:invite, email: nil)
      invitee = general_invite.redeem(email: recipient_email.upcase, password: "verysecurepassword")

      expect(invitee).not_to be_active
      expect(TopicAllowedUser.where(user: invitee, topic: topics)).to be_empty
      expect(pm_invites.map { |invite| invite.reload.redeemable? }).to eq([true, true])

      token = invitee.email_tokens.create!(email: invitee.email, scope: EmailToken.scopes[:signup])
      expect(EmailToken.confirm(token.token, scope: EmailToken.scopes[:signup])).to eq(invitee)

      expect(TopicAllowedUser.where(user: invitee).pluck(:topic_id)).to contain_exactly(
        *topics.map(&:id),
      )
      expect(pm_invites.map { |invite| invite.reload.redemption_count }).to eq([1, 1])

      TopicAllowedUser.where(user: invitee, topic: topics).destroy_all
      %i[signup password_reset email_login].each do |scope|
        token = invitee.email_tokens.create!(email: invitee.email, scope: EmailToken.scopes[scope])
        expect(EmailToken.confirm(token.token, scope: EmailToken.scopes[scope])).to eq(invitee)
        expect(TopicAllowedUser.where(user: invitee, topic: topics)).to be_empty
      end
    end

    it "grants the deferred PM to the corrected invite address after verification" do
      inviter = Fabricate(:admin)
      pm_invite = Fabricate(:invite, email: "original@example.com", invited_by: inviter)
      topic = Fabricate(:private_message_topic, user: inviter)
      pm_invite.topics << topic
      general_invite = Fabricate(:invite, email: nil, max_redemptions_allowed: 2)

      original_recipient = general_invite.redeem(email: pm_invite.email)
      pm_invite.update!(email: "corrected@example.com")
      corrected_recipient = general_invite.redeem(email: pm_invite.email)

      original_recipient.activate
      corrected_recipient.activate

      expect(TopicAllowedUser.exists?(topic: topic, user: original_recipient)).to eq(false)
      expect(TopicAllowedUser.exists?(topic: topic, user: corrected_recipient)).to eq(true)
    end

    it "completes a general-link PM grant after the separate email invite's login link is invalidated" do
      inviter = Fabricate(:admin)
      pm_invite = Fabricate(:invite, email: "recipient@example.com", invited_by: inviter)
      topic = Fabricate(:private_message_topic, user: inviter)
      pm_invite.topics << topic
      general_invite = Fabricate(:invite, email: nil)
      invitee = general_invite.redeem(email: pm_invite.email)

      Invite.invalidate_for_email(invitee.email)
      expect(pm_invite.reload).not_to be_link_valid
      expect(TopicAllowedUser.exists?(topic: topic, user: invitee)).to eq(false)

      invitee.activate

      expect(TopicAllowedUser.exists?(topic: topic, user: invitee)).to eq(true)
    end

    it "returns nil when a token is expired" do
      email_token.update_column(:expired, true)
      expect(EmailToken.confirm(email_token.token)).to be_blank
    end

    it "returns nil when a token is older than a specific time" do
      SiteSetting.email_token_valid_hours = 10
      email_token.update_column(:created_at, 11.hours.ago)
      expect(EmailToken.confirm(email_token.token)).to be_blank
    end

    context "with taken email address" do
      before do
        other_user = Fabricate(:coding_horror)
        email_token.update_attribute :email, other_user.email
      end

      it "returns nil when the email has been taken since the token has been generated" do
        expect(EmailToken.confirm(email_token.token)).to be_blank
      end
    end

    context "with welcome message" do
      it "sends a welcome message when the user is activated" do
        user = EmailToken.confirm(email_token.token)
        expect(user.send_welcome_message).to eq true
      end
    end

    context "with success" do
      let!(:confirmed_user) { EmailToken.confirm(email_token.token) }

      it "returns the correct user" do
        expect(confirmed_user).to eq user
      end

      it "marks the user as active" do
        confirmed_user.reload
        expect(confirmed_user).to be_active
      end

      it "marks the token as confirmed" do
        email_token.reload
        expect(email_token).to be_confirmed
      end

      it "does not confirm the email again" do
        expect(EmailToken.confirm(email_token.token)).to be_blank
      end
    end

    context "when confirms the token and redeems invite" do
      before do
        SiteSetting.must_approve_users = true
        Jobs.run_immediately!
      end

      fab!(:invite) { Fabricate(:invite, email: "test@example.com") }
      fab!(:invited_user) { Fabricate(:user, active: false, email: invite.email) }
      let!(:user_email_token) do
        Fabricate(:email_token, user: invited_user, scope: EmailToken.scopes[:signup])
      end
      let!(:confirmed_invited_user) do
        EmailToken.confirm(user_email_token.token, scope: EmailToken.scopes[:signup])
      end

      it "returns the correct user" do
        expect(confirmed_invited_user).to eq invited_user
      end

      it "marks the user as active" do
        confirmed_invited_user.reload
        expect(confirmed_invited_user).to be_active
      end

      it "marks the token as confirmed" do
        user_email_token.reload
        expect(user_email_token).to be_confirmed
      end

      it "redeems invite" do
        invite.reload
        expect(invite).to be_redeemed
      end

      it "marks the user as approved" do
        expect(confirmed_invited_user).to be_approved
      end
    end

    context "when does not redeem the invite if token is password_reset" do
      before do
        SiteSetting.must_approve_users = true
        Jobs.run_immediately!
      end

      fab!(:invite) { Fabricate(:invite, email: "test@example.com") }
      fab!(:invited_user) { Fabricate(:user, active: false, email: invite.email) }
      let!(:user_email_token) do
        Fabricate(:email_token, user: invited_user, scope: EmailToken.scopes[:password_reset])
      end
      let!(:confirmed_invited_user) do
        EmailToken.confirm(user_email_token.token, scope: EmailToken.scopes[:password_reset])
      end

      it "returns the correct user" do
        expect(confirmed_invited_user).to eq invited_user
      end

      it "marks the user as active" do
        confirmed_invited_user.reload
        expect(confirmed_invited_user).to be_active
      end

      it "marks the token as confirmed" do
        user_email_token.reload
        expect(user_email_token).to be_confirmed
      end

      it "does not redeem invite" do
        invite.reload
        expect(invite).not_to be_redeemed
      end

      it "marks the user as approved" do
        expect(confirmed_invited_user).to be_approved
      end
    end

    context "with expired invite record" do
      before do
        SiteSetting.must_approve_users = true
        Jobs.run_immediately!
      end

      fab!(:invite) { Fabricate(:invite, email: "test@example.com", expires_at: 1.day.ago) }
      fab!(:invited_user) { Fabricate(:user, active: false, email: invite.email) }
      let!(:user_email_token) do
        Fabricate(:email_token, user: invited_user, scope: EmailToken.scopes[:signup])
      end
      let!(:confirmed_invited_user) do
        EmailToken.confirm(user_email_token.token, scope: EmailToken.scopes[:signup])
      end

      it "returns the correct user" do
        expect(confirmed_invited_user).to eq invited_user
      end

      it "marks the user as active" do
        confirmed_invited_user.reload
        expect(confirmed_invited_user).to be_active
      end

      it "marks the token as confirmed" do
        user_email_token.reload
        expect(user_email_token).to be_confirmed
      end

      it "does not redeem invite" do
        invite.reload
        expect(invite).not_to be_redeemed
      end

      it "marks the user as approved" do
        expect(confirmed_invited_user).to be_approved
      end
    end
  end
end
