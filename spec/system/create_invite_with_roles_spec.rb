# frozen_string_literal: true

describe "Creating invites with roles" do
  include ThemeScreenshotMarker

  fab!(:admin)
  fab!(:group)
  fab!(:user) { Fabricate(:user, groups: [group]) }

  let(:user_invited_pending_page) { PageObjects::Pages::UserInvitedPending.new }
  let(:modal) { PageObjects::Modals::CreateInviteWithRoles.new }
  let(:invite_form) { PageObjects::Pages::InviteForm.new }
  let(:cdp) { PageObjects::CDP.new }

  before do
    SiteSetting.enable_invite_modal_with_roles = true

    # Redemption here goes through the password invite form, which the email
    # code flow replaces when enable_local_logins_via_code is on.
    SiteSetting.enable_local_logins_via_code = false
  end

  def open_invite_modal_for(current_user)
    user_invited_pending_page.visit(current_user)
    find(".user-invite-buttons .btn", match: :first).click
  end

  it "confirms access before showing the manual copy button on a new admin invite" do
    SiteSetting.admin_confirm_admin_invite_improvements = true
    Discourse.stubs(:site_creation_date).returns(15.days.ago)
    admin.update!(password: "secure-inviter-password")
    Fabricate(:invite, invited_by: admin)
    sign_in(admin)
    cdp.allow_clipboard

    open_invite_modal_for(admin)
    modal.select_role("admin")
    expect(modal.save_button).to have_text(I18n.t("js.user.invited.invite_roles.create_admin_link"))
    modal.save_button.click

    expect(page).to have_text(I18n.t("js.user.confirm_access.title"))
    expect(page).to have_no_css(".create-invite-with-roles-modal__summary")
    PageObjects::Modals::ConfirmSession.new.submit_password("secure-inviter-password")

    expect(modal).to have_summary
    expect(page).to have_no_css(".copy-button.ok")
    click_button I18n.t("js.user.invited.invite.copy_link")
    cdp.clipboard_has_text?(modal.invite_link_input.value)
  end

  it "resumes an onboarding email invite after email code and two-factor confirmation" do
    Jobs.run_immediately!
    SiteSetting.admin_confirm_admin_invite_improvements = true
    SiteSetting.enable_site_owner_onboarding = true
    SiteSetting.enable_local_logins_via_email = true
    SiteSetting.allow_email_invites = true
    Discourse.stubs(:site_creation_date).returns(15.days.ago)
    admin.activate
    second_factor = Fabricate(:user_second_factor_totp, user: admin)
    sign_in(admin)

    visit("/")
    PageObjects::Components::AdminOnboardingBanner.new.click_step_action("invite_collaborators")
    modal.select_delivery("email")
    modal.form.field("email").fill_in("collaborator@example.com")
    modal.save_button.click

    confirm_session_modal = PageObjects::Modals::ConfirmSession.new
    confirm_session_modal.click_email_code
    expect(page).to have_css(".confirm-session .d-otp-input")
    mail = ActionMailer::Base.deliveries.last
    expect(mail.to).to contain_exactly(admin.email)
    code = mail.subject[/(\d{6})/, 1]
    confirm_session_modal.submit_email_code(code)
    expect(page).to have_current_path("/session/2fa", ignore_query: true)

    find(".second-factor-token-input").fill_in(with: second_factor.totp_object.now)
    find("button[type=submit]").click

    expect(modal).to have_sent_to_message("collaborator@example.com")
  end

  context "when signed in as an admin" do
    fab!(:placeholder_invite) do
      Fabricate(:invite, invited_by: admin, email: "placeholder@example.com")
    end

    before { sign_in(admin) }

    it "can create an admin invite and redeem it end to end" do
      open_invite_modal_for(admin)

      expect(modal).to be_open
      expect(modal).to have_role_toggle
      expect(modal.selected_role).to eq("member")

      modal.select_role("admin")
      screenshot_marker(label: "invite-admins", only: :desktop)

      modal.toggle_advanced_options
      screenshot_marker(label: "invite-admins-advanced", only: :desktop)
      modal.toggle_advanced_options

      modal.select_delivery("email")
      modal.form.field("email").fill_in("future-admin@example.com")
      modal.save_button.click

      expect(modal).to have_sent_to_message("future-admin@example.com")
      expect(modal).to have_summary
      screenshot_marker(label: "invite-admin-sent", only: :desktop)

      invite = Invite.last
      expect(invite.admin).to eq(true)
      expect(invite.email).to eq("future-admin@example.com")
      expect(invite.max_redemptions_allowed).to eq(1)
      expect(modal.invite_link_input.value).to eq(invite.link)

      modal.close
      Capybara.reset_sessions!

      invite_form.open(invite.invite_key)
      invite_form.fill_username("futureadmin")
      invite_form.fill_password("supersecurepassword")
      expect(invite_form).to have_valid_fields
      invite_form.click_create_account
      expect(invite_form).to have_successful_message

      invited_user = User.find_by_username("futureadmin")
      expect(invited_user.moderator).to eq(true)
      expect(invited_user.admin).to eq(false)
      expect(AdminConfirmation.exists_for?(invited_user.id)).to eq(true)

      token = Discourse.redis.get("admin-confirmation:#{invited_user.id}")
      AdminConfirmation.find_by_code(token).email_confirmed!
      expect(invited_user.reload.admin).to eq(true)
    end

    it "marks the invite step complete when inviting an admin from the banner" do
      SiteSetting.enable_site_owner_onboarding = true
      banner = PageObjects::Components::AdminOnboardingBanner.new

      visit("/")
      expect(banner.step_not_completed?("invite_collaborators")).to eq(true)
      screenshot_marker(label: "invite-onboarding-banner", only: :desktop)

      banner.click_step_action("invite_collaborators")
      expect(modal).to be_open
      expect(modal.selected_role).to eq("admin")

      modal.select_delivery("email")
      modal.form.field("email").fill_in("collaborator@example.com")
      modal.save_button.click
      expect(modal).to have_summary
      modal.close

      expect(banner.step_completed?("invite_collaborators")).to eq(true)
    end

    it "can create an admin invite link with a domain restriction" do
      cdp.allow_clipboard

      open_invite_modal_for(admin)

      modal.select_role("admin")
      modal.toggle_advanced_options
      modal.form.field("domain").fill_in("example.com")
      modal.save_button.click

      expect(modal).to have_summary
      cdp.clipboard_has_text?(Invite.last.link)

      invite = Invite.last
      expect(invite.admin).to eq(true)
      expect(invite.email).to eq(nil)
      expect(invite.domain).to eq("example.com")
      expect(invite.max_redemptions_allowed).to eq(1)
    end

    it "can create a member link invite with a domain restriction" do
      cdp.allow_clipboard

      open_invite_modal_for(admin)

      expect(modal.selected_role).to eq("member")
      screenshot_marker(label: "invite-members", only: :desktop)

      modal.toggle_advanced_options
      screenshot_marker(label: "invite-members-advanced", only: :desktop)

      modal.form.field("domain").fill_in("example.com")
      modal.save_button.click

      expect(modal).to have_summary
      cdp.clipboard_has_text?(Invite.last.link)
      expect(page).to have_css(".copy-button.ok")
      screenshot_marker(label: "invite-created", only: :desktop)

      invite = Invite.last
      expect(invite.admin).to eq(false)
      expect(invite.domain).to eq("example.com")
      cdp.clipboard_has_text?(invite.link)
    end

    it "can create a member email invite" do
      open_invite_modal_for(admin)

      modal.select_delivery("email")
      modal.form.field("email").fill_in("new-member@example.com")
      screenshot_marker(label: "invite-members-email", only: :desktop)
      modal.save_button.click

      expect(modal).to have_email_sent_confirmation("new-member@example.com")
      screenshot_marker(label: "invite-email-sent", only: :desktop)

      invite = Invite.last
      expect(invite.admin).to eq(false)
      expect(invite.email).to eq("new-member@example.com")
    end

    it "locks the role when editing an invite from the summary" do
      open_invite_modal_for(admin)

      modal.select_role("admin")
      modal.select_delivery("email")
      modal.form.field("email").fill_in("future-admin@example.com")
      modal.save_button.click
      expect(modal).to have_summary

      modal.edit_button.click

      expect(modal).to have_no_role_toggle
      expect(modal.save_button).to have_text(I18n.t("js.user.invited.invite_roles.update"))

      modal.cancel_button.click
      expect(modal).to have_summary
    end
  end

  context "when signed in as a regular user who can invite" do
    fab!(:placeholder_invite) do
      Fabricate(:invite, invited_by: user, email: "placeholder@example.com")
    end

    before do
      SiteSetting.invite_allowed_groups = group.id.to_s
      sign_in(user)
    end

    it "does not offer the admins option" do
      open_invite_modal_for(user)

      expect(modal).to be_open
      expect(modal).to have_no_role_toggle
    end

    it "attaches the group when inviting from a group page" do
      group.add_owner(user)
      group_page = PageObjects::Pages::Group.new

      cdp.allow_clipboard
      group_page.visit(group)
      group_page.invite_members

      expect(modal).to be_open
      modal.save_button.click
      expect(modal).to have_summary
      modal.close

      user_invited_pending_page.visit(user)
      expect(user_invited_pending_page.latest_invite).to have_group(group)
    end
  end

  context "in empty state" do
    fab!(:user_without_invites) { Fabricate(:user, groups: [group]) }

    before do
      SiteSetting.invite_allowed_groups = group.id.to_s
      sign_in(user_without_invites)
    end

    it "can open the invite modal from the empty state button" do
      user_invited_pending_page.visit(user_without_invites)
      find(".empty-state .btn-primary").click

      expect(modal).to be_open
    end
  end
end
