# frozen_string_literal: true

RSpec.describe EmailLoginCode::Redeem do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:email) }
    it { is_expected.to validate_presence_of(:code) }
    it { is_expected.not_to allow_values("12345", "abcdef").for(:code) }
    it { is_expected.to validate_length_of(:name).is_at_most(255) }
    it { is_expected.to validate_length_of(:username).is_at_most(UsernameValidator::MAX_RAW_CHARS) }
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    let(:params) { { email:, code:, username: } }
    let(:username) { "chosen_username" }
    let(:dependencies) { { ip_address: "127.0.0.1" } }
    let(:email) { "newuser@example.com" }

    let!(:login_code) { EmailLoginCode.generate!(email:) }

    let(:code) { login_code.code }

    context "when contract isn't valid" do
      let(:code) { "12345" }

      it { is_expected.to fail_a_contract }
    end

    context "when username exceeds MAX_RAW_CHARS" do
      let(:username) { "a" * (UsernameValidator::MAX_RAW_CHARS + 1) }

      it { is_expected.to fail_a_contract }

      it "does not consume the code or create a user" do
        result

        expect(login_code.reload.consumed_at).to be_nil
        expect(User.find_by_email(email)).to be_nil
      end
    end

    context "when there is no active code for the email" do
      before { login_code.consume! }

      it { is_expected.to fail_to_find_a_model(:login_code) }
    end

    context "when the code was issued for password reset" do
      let(:login_code) { EmailLoginCode.generate!(email:, purpose: :password_reset) }

      it { is_expected.to fail_to_find_a_model(:login_code) }
    end

    context "when the code is wrong" do
      let(:code) { login_code.code == "000000" ? "000001" : "000000" }

      it { is_expected.to fail_a_policy(:code_matches) }
    end

    context "when the email is unknown and registrations are disabled" do
      before { SiteSetting.allow_new_registrations = false }

      it { is_expected.to fail_a_policy(:can_register_new_account) }

      it "does not consume the code or create a user" do
        result

        expect(login_code.reload.consumed_at).to be_nil
        expect(User.find_by_email(email)).to be_nil
      end
    end

    context "when the email domain is blocked" do
      let(:email) { "jane@blocked.com" }

      before { SiteSetting.blocked_email_domains = "blocked.com" }

      it { is_expected.to fail_a_policy(:can_register_new_account) }

      it "does not consume the code or create a user" do
        result

        expect(login_code.reload.consumed_at).to be_nil
        expect(User.find_by_email(email)).to be_nil
      end
    end

    context "when the email is screened" do
      let(:email) { "jane@example.com" }

      before { Fabricate(:screened_email, email:, action_type: ScreenedEmail.actions[:block]) }

      it { is_expected.to fail_a_policy(:can_register_new_account) }
    end

    context "when the email domain is not in the allowlist" do
      let(:email) { "jane@example.com" }

      before { SiteSetting.allowed_email_domains = "allowed.com" }

      it { is_expected.to fail_a_policy(:can_register_new_account) }
    end

    context "when the email matches an existing account only after normalization" do
      fab!(:other_user) { Fabricate(:user, email: "foobar@example.com") }

      let(:email) { "foo.bar@example.com" }

      before { SiteSetting.normalize_emails = true }

      it { is_expected.to fail_a_policy(:email_available_for_new_account) }

      it "does not consume the code or create a user" do
        result

        expect(login_code.reload.consumed_at).to be_nil
        expect(User.find_by_email(email)).to be_nil
      end
    end

    context "when required signup fields exist" do
      fab!(:user_field)

      it { is_expected.to fail_a_policy(:required_fields_provided) }

      it "does not consume the code" do
        result

        expect(login_code.reload.consumed_at).to be_nil
      end

      context "when the field values are provided" do
        let(:params) { { email:, code:, username:, user_fields: { user_field.id.to_s => "Dev" } } }

        it { is_expected.to run_successfully }

        it "saves the field value on the new user" do
          expect(result[:user].custom_fields["user_field_#{user_field.id}"]).to eq("Dev")
        end

        context "when a field is not shown on signup" do
          fab!(:hidden_field) do
            Fabricate(:user_field, requirement: "optional", show_on_signup: false)
          end

          let(:params) do
            {
              email:,
              code:,
              username:,
              user_fields: {
                user_field.id.to_s => "Dev",
                hidden_field.id.to_s => "Secret",
              },
            }
          end

          it "ignores values for fields that aren't shown on signup" do
            user = result[:user]

            expect(user.custom_fields["user_field_#{user_field.id}"]).to eq("Dev")
            expect(user.custom_fields["user_field_#{hidden_field.id}"]).to be_nil
          end
        end

        context "with optional number fields" do
          fab!(:age_field) { Fabricate(:user_field, field_type: "number", requirement: "optional") }
          fab!(:score_field) do
            Fabricate(:user_field, field_type: "number", requirement: "optional")
          end

          let(:params) do
            {
              email:,
              code:,
              username:,
              user_fields: {
                user_field.id.to_s => "Dev",
                age_field.id.to_s => " 42 ",
                score_field.id.to_s => "abc",
              },
            }
          end

          it "stores numbers and discards values that aren't numbers" do
            user = result[:user]

            expect(user.custom_fields["user_field_#{age_field.id}"]).to eq("42")
            expect(user.custom_fields["user_field_#{score_field.id}"]).to be_nil
          end
        end
      end

      context "when a required field is hidden from signup" do
        fab!(:hidden_required_field) do
          Fabricate(:user_field, requirement: "for_all_users", show_on_signup: false)
        end

        let(:params) { { email:, code:, username:, user_fields: { user_field.id.to_s => "Dev" } } }

        it "does not require fields the signup form can't collect" do
          expect(result).to run_successfully
        end
      end

      context "when user_fields is malformed" do
        let(:params) { { email:, code:, username:, user_fields: "not-a-hash" } }

        it "fails as a missing field instead of raising" do
          expect { result }.not_to raise_error
          expect(result).to fail_a_policy(:required_fields_provided)
        end
      end

      context "when the email belongs to an existing user" do
        fab!(:user)

        let(:email) { user.email }

        it { is_expected.to run_successfully }
      end
    end

    context "when a required dropdown field is present at signup" do
      fab!(:dropdown_field) do
        Fabricate(:user_field, field_type: "dropdown").tap do |field|
          field.user_field_options.create!(value: "Dev")
        end
      end

      let(:params) do
        { email:, code:, username:, user_fields: { dropdown_field.id.to_s => value } }
      end

      context "when the value is not one of the field's options" do
        let(:value) { "Staff" }

        it { is_expected.to fail_a_policy(:required_fields_provided) }

        it "does not consume the code or create a user" do
          result

          expect(login_code.reload.consumed_at).to be_nil
          expect(User.find_by_email(email)).to be_nil
        end
      end

      context "when the value is one of the field's options" do
        let(:value) { "Dev" }

        it { is_expected.to run_successfully }

        it "saves the option on the new user" do
          expect(result[:user].custom_fields["user_field_#{dropdown_field.id}"]).to eq("Dev")
        end
      end
    end

    context "when an optional multiselect field gets values that aren't options" do
      fab!(:multiselect_field) do
        Fabricate(:user_field, field_type: "multiselect", requirement: "optional").tap do |field|
          field.user_field_options.create!(value: "Axe")
          field.user_field_options.create!(value: "Sword")
        end
      end

      let(:params) do
        {
          email:,
          code:,
          username:,
          user_fields: {
            multiselect_field.id.to_s => %w[Axe Juice Sword],
          },
        }
      end

      it { is_expected.to run_successfully }

      it "saves only the configured options" do
        expect(result[:user].custom_fields["user_field_#{multiselect_field.id}"]).to eq(
          %w[Axe Sword],
        )
      end
    end

    context "when a required number field gets a value that isn't a number" do
      fab!(:user_field) { Fabricate(:user_field, field_type: "number") }

      let(:params) { { email:, code:, username:, user_fields: { user_field.id.to_s => "abc" } } }

      it { is_expected.to fail_a_policy(:required_fields_provided) }
    end

    context "when a full name is required at signup" do
      before { SiteSetting.full_name_requirement = "required_at_signup" }

      it { is_expected.to fail_a_policy(:required_full_name_provided) }

      it "does not consume the code" do
        result

        expect(login_code.reload.consumed_at).to be_nil
      end

      context "when the name is only whitespace" do
        let(:params) { { email:, code:, username:, name: "   " } }

        it { is_expected.to fail_a_policy(:required_full_name_provided) }
      end

      context "when a name is provided" do
        let(:params) { { email:, code:, username:, name: "Jane Doe" } }

        it { is_expected.to run_successfully }

        it "saves the name on the new user" do
          expect(result[:user].name).to eq("Jane Doe")
        end
      end

      context "when the verified owner chooses a password" do
        let(:params) do
          { email:, code:, username:, name: "猫 Owner", password: "verified-owner-猫-password" }
        end

        it "keeps the password supplied with the verified signup" do
          user = result[:user]
          expect(user).to be_active
          expect(user.confirm_password?(params[:password])).to eq(true)
        end
      end

      context "when the email belongs to an existing active user" do
        fab!(:user)

        let(:email) { user.email }

        it { is_expected.to run_successfully }
      end
    end

    context "when the username is missing" do
      before { params.delete(:username) }

      it "requires a username without consuming the code or creating an account" do
        expect(result).to fail_a_policy(:required_username_provided)
        expect(login_code.reload.consumed_at).to be_nil
        expect(User.find_by_email(email)).to be_nil
      end
    end

    context "when the username is only whitespace" do
      let(:username) { "   " }

      it "requires a username without consuming the code or creating an account" do
        expect(result).to fail_a_policy(:required_username_provided)
        expect(login_code.reload.consumed_at).to be_nil
        expect(User.find_by_email(email)).to be_nil
      end
    end

    context "when the username is reserved" do
      let(:username) { "reserved_name" }

      before { SiteSetting.reserved_usernames = "reserved_name" }

      it "rejects the username without consuming the code or creating an account" do
        expect(result).to fail_a_policy(:username_allowed)
        expect(login_code.reload.consumed_at).to be_nil
        expect(User.find_by_email(email)).to be_nil
      end
    end

    context "when the username has surrounding whitespace" do
      let(:username) { "  chosen_username  " }

      it "creates the account with the trimmed username" do
        expect(result).to run_successfully
        expect(result[:user].username).to eq(username.strip)
      end
    end

    context "when the username is invalid" do
      let(:username) { "invalid username" }

      it "rejects the username without consuming the code or creating an account" do
        expect(result).to fail_with_an_invalid_model(:user)
        expect(login_code.reload.consumed_at).to be_nil
        expect(User.find_by_email(email)).to be_nil
      end
    end

    context "when the username is already taken" do
      fab!(:other_user) { Fabricate(:user, username: "taken_username") }

      let(:username) { "taken_username" }

      it "rejects the username without consuming the code or creating an account" do
        expect(result).to fail_with_an_invalid_model(:user)
        expect(login_code.reload.consumed_at).to be_nil
        expect(User.find_by_email(email)).to be_nil
      end
    end

    context "when the email is unknown" do
      let(:email) { "jane@example.com" }

      it { is_expected.to run_successfully }

      it "does not create an account or consume the code when confirmation fails" do
        callback = ->(user, *) { raise ActiveRecord::RecordInvalid.new(user) }
        DiscourseEvent.on(:user_confirmed_email, &callback)

        expect(result).to fail_a_step(:activate_user)
        expect(User.find_by_email(email)).to be_nil
        expect(login_code.reload.consumed_at).to be_nil
      ensure
        DiscourseEvent.off(:user_confirmed_email, &callback)
      end

      it "consumes the code" do
        expect { result }.to change { login_code.reload.consumed_at }.from(nil)
      end

      it "creates an active user with a confirmed email and no password" do
        user = result[:user]

        expect(user).to be_active
        expect(user.email).to eq(email)
        expect(user).to be_email_confirmed
        expect(user.password_hash).to be_nil
        expect(user.registration_ip_address.to_s).to eq("127.0.0.1")
      end

      it "uses the chosen username and leaves the optional name blank" do
        expect(result[:user].username).to eq(username)
        expect(result[:user].name).to be_blank
      end

      context "when a name is provided" do
        let(:params) { { email:, code:, username:, name: "Jane Doe" } }

        it "saves the name even though it isn't required" do
          expect(result[:user].name).to eq("Jane Doe")
        end
      end

      it "enqueues the welcome message" do
        SiteSetting.send_welcome_message = true

        expect { result }.to change {
          Jobs::SendSystemMessage.jobs.count do |job|
            job["args"][0]["message_type"] == "welcome_user"
          end
        }.by(1)
      end
    end

    context "when a staged user chooses an invalid username" do
      fab!(:staged_user) { Fabricate(:staged, email: "invited@example.com", active: false) }

      let(:email) { staged_user.email }
      let(:username) { "invalid username" }

      it "preserves the staged account and code for another attempt" do
        expect { result }.to not_change { staged_user.reload.username }.and(
          not_change { staged_user.reload.staged },
        )
        expect(result).to fail_with_an_invalid_model(:user)
        expect(staged_user.reload).not_to be_active
        expect(login_code.reload.consumed_at).to be_nil
      end
    end

    context "when the email belongs to a staged user" do
      fab!(:staged_user) { Fabricate(:staged, active: false) }

      let(:email) { staged_user.email }

      it { is_expected.to run_successfully }

      it "does not claim a staged account changed by another signup before the row lock" do
        login_code
        allow_any_instance_of(User).to receive(
          :with_lock,
        ).and_wrap_original do |lock, *args, &block|
          staged_user.update!(staged: false)
          lock.call(*args, &block)
        end

        expect(result).not_to run_successfully
        expect(login_code.reload.consumed_at).to be_nil
        expect(staged_user.reload).not_to be_active
      end

      it "removes a password left on a staged account that staff activated" do
        Fabricate(:email_token, user: staged_user, confirmed: true)
        staged_user.update!(active: true, password: "attacker-password")

        expect(result).to run_successfully
        expect(staged_user.reload.user_password).to be_nil
      end

      it "keeps the password supplied by the verified owner" do
        staged_user.password = "attacker-password"
        staged_user.save!
        params[:password] = "verified-owner-password"

        expect(result).to run_successfully
        expect(staged_user.reload.confirm_password?(params[:password])).to eq(true)
        expect(staged_user.confirm_password?("attacker-password")).to eq(false)
      end

      it "removes an unverified OAuth account when the verified owner chooses a password" do
        association =
          Fabricate(:user_associated_account, user: staged_user, provider_name: "github")
        params[:password] = "verified-owner-password"

        expect(result).to run_successfully
        expect(staged_user.reload.confirm_password?(params[:password])).to eq(true)
        expect(UserAssociatedAccount.where(id: association.id)).not_to exist
      end

      it "keeps the chosen password when a staged account was previously used" do
        staged_user.update!(last_seen_at: 1.day.ago)
        params[:password] = "verified-owner-password"

        expect(result).to run_successfully
        expect(staged_user.reload.confirm_password?(params[:password])).to eq(true)
      end

      it "unstages and activates the existing user, keeping its name" do
        user = result[:user]

        expect(user.id).to eq(staged_user.id)
        expect(user).not_to be_staged
        expect(user).to be_active
        expect(user.name).to eq(staged_user.name)
        expect(login_code.reload.consumed_at).to be_present
      end
    end

    context "when the email belongs to an existing inactive user" do
      fab!(:inactive_user) { Fabricate(:user, active: false) }

      let(:email) { inactive_user.email }

      it "rejects a code when the account email changes before the lock is acquired" do
        login_code
        code
        allow_any_instance_of(User).to receive(:lock!).and_wrap_original do |lock, *args|
          inactive_user.update!(email: "changed@example.com")
          lock.call(*args)
        end

        expect(result).to fail_a_step(:consume_code)
        expect(login_code.reload.consumed_at).to be_nil
        expect(inactive_user.reload).not_to be_active
      end

      it { is_expected.to run_successfully }

      it "activates the user and consumes the code" do
        user = result[:user]

        expect(user.id).to eq(inactive_user.id)
        expect(user.reload).to be_active
        expect(login_code.reload.consumed_at).to be_present
      end

      it "preserves the password and code when activation fails validation" do
        field = Fabricate(:user_field, show_on_profile: true)
        inactive_user.set_user_field(field.id, "newlyblocked")
        inactive_user.custom_fields["activation_reminder"] = true
        inactive_user.save!
        Fabricate(:watched_word, word: "newlyblocked", action: WatchedWord.actions[:block])

        expect(result).to fail_a_step(:activate_user)
        expect(inactive_user.reload).not_to be_active
        expect(inactive_user.confirm_password?("myawesomepassword")).to eq(true)
        expect(inactive_user.email_tokens.where(confirmed: true)).not_to exist
        expect(login_code.reload.consumed_at).to be_nil
      end

      it "rolls back redemption when a confirmation callback fails" do
        callback = ->(user, *) { raise ActiveRecord::RecordInvalid.new(user) }
        DiscourseEvent.on(:user_confirmed_email, &callback)

        expect(result).to fail_a_step(:activate_user)
        expect(inactive_user.reload).not_to be_active
        expect(inactive_user.confirm_password?("myawesomepassword")).to eq(true)
        expect(inactive_user.email_tokens.where(confirmed: true)).not_to exist
        expect(login_code.reload.consumed_at).to be_nil
      ensure
        DiscourseEvent.off(:user_confirmed_email, &callback)
      end
    end

    context "when the email belongs to an existing active user" do
      fab!(:user)

      let(:email) { user.email }
      let(:username) { nil }

      it { is_expected.to run_successfully }

      context "when a new account is required" do
        let(:params) { { email:, code:, new_account_required: true } }

        it { is_expected.to fail_a_policy(:new_account_available) }

        it "does not consume the code" do
          result

          expect(login_code.reload.consumed_at).to be_nil
        end
      end

      it "ignores a supplied username when logging in" do
        params[:username] = "replacement_name"

        expect { result }.not_to change { user.reload.username }
        expect(result).to run_successfully
      end

      context "when the code is sent to a secondary email" do
        fab!(:secondary_email) { Fabricate(:secondary_email, user: user) }

        let(:email) { secondary_email.email }

        it "logs in the existing user" do
          expect(result).to run_successfully
          expect(result[:user]).to eq(user)
          expect(login_code.reload.consumed_at).to be_present
        end
      end

      it "returns the user and consumes the code" do
        expect(result[:user]).to eq(user)
        expect(login_code.reload.consumed_at).to be_present
      end

      it "does not enqueue another welcome message" do
        expect { result }.not_to change { Jobs::SendSystemMessage.jobs.size }
      end

      it "succeeds even when registrations are disabled" do
        SiteSetting.allow_new_registrations = false

        expect(result).to run_successfully
      end
    end

    context "when an active DiscourseConnect account has a deferred PM grant" do
      fab!(:inviter, :admin)
      fab!(:pm_invite) { Fabricate(:invite, email: "invitee@example.com", invited_by: inviter) }
      fab!(:topic) { Fabricate(:private_message_topic, user: inviter) }
      fab!(:invitee) { Fabricate(:active_user, email: pm_invite.email) }

      let(:email) { invitee.email }

      before do
        Fabricate(:single_sign_on_record, user: invitee, external_email: "other@example.com")
        Fabricate(
          :invited_user,
          invite: pm_invite,
          user: invitee,
          private_topic_grants_pending: true,
        )
        pm_invite.topics << topic
      end

      it "completes the deferred PM grant after verifying the invited address" do
        expect(result).to run_successfully
        expect(TopicAllowedUser.exists?(topic: topic, user: invitee)).to eq(true)
      end

      context "when the code verifies a secondary address" do
        let(:email) { Fabricate(:secondary_email, user: invitee).email }

        it "returns the user without completing the grant for the primary address" do
          expect(result).to run_successfully
          expect(result[:user]).to eq(invitee)
          expect(TopicAllowedUser.exists?(topic: topic, user: invitee)).to eq(false)
        end
      end
    end

    context "when users must be approved" do
      before do
        SiteSetting.must_approve_users = true
        Jobs.run_immediately!
      end

      it { is_expected.to run_successfully }

      it "creates an unapproved user with a pending reviewable" do
        user = result[:user]

        expect(user).not_to be_approved
        expect(ReviewableUser.pending.find_by(target: user)).to be_present
      end

      context "when the email domain is auto-approved" do
        before { SiteSetting.auto_approve_email_domains = "example.com" }

        it "creates an approved user" do
          expect(result[:user]).to be_approved
        end
      end
    end

    context "when the new account is awaiting approval" do
      before { SiteSetting.must_approve_users = true }

      it "does not enqueue the welcome message until it can access the forum" do
        expect { result }.not_to change {
          Jobs::SendSystemMessage.jobs.count do |job|
            job["args"][0]["message_type"] == "welcome_user"
          end
        }
      end
    end
  end
end
