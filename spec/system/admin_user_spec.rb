# frozen_string_literal: true

describe "Admin User Page" do
  with_select_controls(false)

  fab!(:current_user, :admin)

  let(:admin_users_page) { PageObjects::Pages::AdminUsers.new }
  let(:admin_user_page) { PageObjects::Pages::AdminUser.new }
  let(:suspend_user_modal) { PageObjects::Modals::PenalizeUser.new("suspend") }
  let(:silence_user_modal) { PageObjects::Modals::PenalizeUser.new("silence") }

  before { sign_in(current_user) }

  # parity: users.show.bot-api-keys
  it "shows a bot's active key count and a link to manage its keys" do
    bot = Fabricate(:bot, interactive_bot: true)
    Fabricate(:api_key, user: bot)
    Fabricate(:api_key, user: bot, revoked_at: 1.day.ago)

    admin_user_page.visit(bot)

    row = find(".interactive-bot + .admin-user__api-keys")
    expect(row).to have_css(".field", text: I18n.t("admin_js.admin.api.active_keys"))
    expect(row).to have_css(".value", exact_text: "1")
    expect(row).to have_css(".controls a", count: 1)
    expect(row).to have_link(
      I18n.t("admin_js.admin.api.manage_keys"),
      href: "/admin/api/keys?username=#{bot.username}",
    )
  end

  it "aligns bot account controls and help text with the other user details" do
    bot = Fabricate(:bot, interactive_bot: true)

    resize_window(width: 1000) do
      admin_user_page.visit(bot)
      expect(page).to have_css(".interactive-bot > .controls")
      positions = page.evaluate_script(<<~JS)
        [".interactive-bot", ".admin-user__api-keys", ".username", ".bounce-score"].map(
          (row) => document.querySelector(`.admin-user__details > ${row} > .controls`).getBoundingClientRect().left
        )
      JS
      expect(positions).to all(eq(positions.first))
    end
  end

  # parity: users.show.trust-level
  it "updates the trust level and lock state without reloading the page" do
    user = Fabricate(:user, trust_level: TrustLevel[2])
    admin_user_page.visit(user)

    state = ".admin-user__trust-level-state"
    expect(page).to have_css(state, exact_text: "Automatic")
    page.execute_script("document.body.dataset.trustLevelTest = 'same-page'")
    click_button "Lock level"

    expect(page).to have_css(state, exact_text: "Locked")
    expect(admin_user_page).to have_change_trust_level_dropdown_enabled
    click_button "Unlock level"

    expect(page).to have_css(state, exact_text: "Automatic")
    expect(page).to have_button("Lock level")
    expect(page).to have_css(".change-trust-level-dropdown .select-kit-header[data-value='0']")
    expect(page).to have_css("body[data-trust-level-test='same-page']")
  end

  context "when visiting an admin's or a moderator's page" do
    fab!(:admin)
    fab!(:moderator)

    # parity: users.show.staff-no-penalties
    it "doesn't display the suspend or silence buttons for staff accounts" do
      admin_user_page.visit(admin)

      expect(admin_user_page).to have_no_suspend_button
      expect(admin_user_page).to have_no_silence_button

      admin_user_page.visit(moderator)

      expect(admin_user_page).to have_no_suspend_button
      expect(admin_user_page).to have_no_silence_button
    end
  end

  context "when approving a user with a previously rejected reviewable" do
    before { SiteSetting.must_approve_users = true }

    # parity: users.show.approve
    it "approves the user from the admin profile page" do
      stuck_user = Fabricate(:user, active: true, approved: false)
      Fabricate(:reviewable_user, target: stuck_user, status: Reviewable.statuses[:rejected])

      admin_user_page.visit(stuck_user)
      admin_user_page.click_approve_button
      expect(admin_user_page).to have_approve_success
      expect(stuck_user.reload).to be_approved
    end
  end

  context "when visiting a regular user's page" do
    fab!(:user) { Fabricate(:user, ip_address: "93.123.44.90") }
    fab!(:similar_user) { Fabricate(:user, ip_address: user.ip_address) }
    fab!(:another_mod) { Fabricate(:moderator, ip_address: user.ip_address) }
    fab!(:another_admin) { Fabricate(:admin, ip_address: user.ip_address) }

    # parity: users.show.happy-path
    it "shows the username, moderation buttons, and same-IP accounts before granting moderation" do
      admin_user_page.visit(user)

      expect(page).to have_css(".display-row.username")
      expect(page.title).to eq("#{user.username} - Users - Admin - Discourse")
      expect(admin_user_page).to have_suspend_button
      expect(admin_user_page).to have_silence_button

      find(".ip-lookup-trigger").click

      expect(page).to have_content("#{I18n.t("js.ip_lookup.other_accounts")}\n3")

      table = page.find(".other-accounts table")
      expect(table).to have_content(similar_user.username)
      expect(table).to have_content(another_mod.username)
      expect(table).to have_content(another_admin.username)

      # Close the lookup before opening the confirmation on the same profile.
      find(".ip-lookup-trigger[aria-expanded='true']").click
      expect(page).to have_no_css(".other-accounts table")

      dialog = PageObjects::Components::Dialog.new

      admin_user_page.click_grant_moderation_button
      expect(dialog).to have_content(
        I18n.t("admin_js.admin.user.grant_moderation_confirm", username: user.username),
      )

      dialog.click_no
      expect(dialog).to be_closed
      expect(user.reload.moderator).to eq(false)

      admin_user_page.click_grant_moderation_button
      dialog.click_yes
      expect(page).to have_no_css(".btn.grant-moderation")
      expect(user.reload.moderator).to eq(true)
    end

    describe "the upcoming changes section" do
      fab!(:group1) { Fabricate(:group, name: "test_group_1") }
      fab!(:group2) { Fabricate(:group, name: "test_group_2") }

      before do
        mock_upcoming_change_metadata(
          {
            enable_upload_debug_mode: {
              impact: "feature,all_members",
              status: :beta,
              impact_type: "feature",
              impact_role: "all_members",
            },
          },
        )
      end

      def open_upcoming_changes
        admin_user_page.open_upcoming_changes_modal
      end

      # parity: users.show.upcoming-changes
      it "shows the upcoming change enabled or disabled for everyone with the matching reason" do
        SiteSetting.enable_upload_debug_mode = true
        admin_user_page.visit(user)
        open_upcoming_changes
        expect(admin_user_page).to have_upcoming_change("enable_upload_debug_mode")
        expect(admin_user_page.upcoming_change("enable_upload_debug_mode")).to be_enabled
        expect(admin_user_page.upcoming_change("enable_upload_debug_mode")).to have_reason(
          "enabled_for_everyone",
        )
        expect(
          admin_user_page.upcoming_change("enable_upload_debug_mode"),
        ).to have_no_specific_groups

        SiteSetting.enable_upload_debug_mode = false
        admin_user_page.visit(user)
        open_upcoming_changes
        expect(admin_user_page).to have_upcoming_change("enable_upload_debug_mode")
        expect(admin_user_page.upcoming_change("enable_upload_debug_mode")).to be_disabled
        expect(admin_user_page.upcoming_change("enable_upload_debug_mode")).to have_reason(
          "enabled_for_no_one",
        )
        expect(
          admin_user_page.upcoming_change("enable_upload_debug_mode"),
        ).to have_no_specific_groups
      end

      context "when the change is enabled for specific groups" do
        before do
          SiteSetting.enable_upload_debug_mode = true
          Fabricate(
            :site_setting_group,
            name: "enable_upload_debug_mode",
            group_ids: "#{group1.id}|#{group2.id}",
          )
        end

        it "shows the groups the user belongs to as they are added" do
          group1.add(user)
          admin_user_page.visit(user)
          open_upcoming_changes
          expect(admin_user_page).to have_upcoming_change("enable_upload_debug_mode")
          expect(admin_user_page.upcoming_change("enable_upload_debug_mode")).to be_enabled
          expect(admin_user_page.upcoming_change("enable_upload_debug_mode")).to have_reason(
            "in_specific_groups",
          )
          expect(
            admin_user_page.upcoming_change("enable_upload_debug_mode"),
          ).to have_specific_groups(["test_group_1"])

          group2.add(user)
          admin_user_page.visit(user)
          open_upcoming_changes
          expect(admin_user_page).to have_upcoming_change("enable_upload_debug_mode")
          expect(admin_user_page.upcoming_change("enable_upload_debug_mode")).to be_enabled
          expect(admin_user_page.upcoming_change("enable_upload_debug_mode")).to have_reason(
            "in_specific_groups",
          )
          expect(
            admin_user_page.upcoming_change("enable_upload_debug_mode"),
          ).to have_specific_groups(%w[test_group_1 test_group_2])
        end

        context "when the user does not belong to any of those groups" do
          it "displays the upcoming change with disabled status, correct reason, and no specific groups" do
            admin_user_page.visit(user)
            open_upcoming_changes
            expect(admin_user_page).to have_upcoming_change("enable_upload_debug_mode")
            expect(admin_user_page.upcoming_change("enable_upload_debug_mode")).to be_disabled
            expect(admin_user_page.upcoming_change("enable_upload_debug_mode")).to have_reason(
              "not_in_specific_groups",
            )
            expect(
              admin_user_page.upcoming_change("enable_upload_debug_mode"),
            ).to have_no_specific_groups
          end
        end
      end

      it "does not show conceptual upcoming changes" do
        mock_upcoming_change_metadata(
          {
            enable_upload_debug_mode: {
              impact: "feature,all_members",
              status: :beta,
              impact_type: "feature",
              impact_role: "all_members",
            },
            about_page_extra_groups_show_description: {
              impact: "feature,all_members",
              status: :conceptual,
              impact_type: "feature",
              impact_role: "all_members",
            },
          },
        )

        admin_user_page.visit(user)
        open_upcoming_changes
        expect(admin_user_page).to have_upcoming_change("enable_upload_debug_mode")
        expect(admin_user_page).to have_no_upcoming_change(
          "about_page_extra_groups_show_description",
        )
      end
    end

    describe "the suspend user modal" do
      before { admin_user_page.visit(user) }

      # parity: users.show.suspend
      it "suspends the user along with a selected similar user and unsuspends the user" do
        admin_user_page.click_suspend_button

        expect(suspend_user_modal.similar_users).to contain_exactly(similar_user.username)
        expect(admin_user_page.similar_users_warning).to include(
          I18n.t("admin_js.admin.user.other_matches", count: 1, username: user.username),
        )

        suspend_user_modal.select_similar_user(similar_user.username)
        suspend_user_modal.fill_in_suspend_reason("spamming")
        suspend_user_modal.set_future_date("tomorrow")
        suspend_user_modal.perform
        expect(suspend_user_modal).to be_closed

        expect(page).to have_css(".suspension-info")
        expect(similar_user.reload).to be_suspended

        admin_user_page.click_unsuspend_button
        expect(page).not_to have_css(".suspension-info")
      end

      # parity: users.show.suspend.already-suspended
      it "displays error when used is already suspended" do
        admin_user_page.click_suspend_button
        suspend_user_modal.fill_in_suspend_reason("spamming")
        suspend_user_modal.set_future_date("tomorrow")

        user.update!(suspended_till: 1.day.from_now)
        StaffActionLogger.new(current_user).log_user_suspend(user, "spamming")

        suspend_user_modal.perform

        expect(suspend_user_modal).to have_error_message(
          "User was already suspended by #{current_user.username} just now.",
        )
        expect(suspend_user_modal).to be_open
      end
    end

    describe "the silence user modal" do
      before { admin_user_page.visit(user) }

      shared_examples "silencing until a picked date" do
        # parity: users.show.silence
        it "silences and unsilences the user after showing the shared-IP matches" do
          admin_user_page.click_silence_button

          expect(silence_user_modal.similar_users).to contain_exactly(similar_user.username)
          expect(admin_user_page.similar_users_warning).to include(
            I18n.t("admin_js.admin.user.other_matches", count: 1, username: user.username),
          )

          silence_user_modal.fill_in_silence_reason("spamming")
          silence_user_modal.set_future_date("tomorrow")
          silence_user_modal.perform

          expect(silence_user_modal).to be_closed
          expect(page).to have_css(".silence-info")

          admin_user_page.click_unsilence_button
          expect(page).not_to have_css(".silence-info")
        end
      end

      include_examples "silencing until a picked date"

      context "with the new select controls" do
        with_select_controls(true)

        # The outer hook visited the page before the flag was on.
        before { admin_user_page.visit(user) }

        include_examples "silencing until a picked date"
      end
    end
  end

  describe "custom groups" do
    fab!(:user)
    fab!(:group)

    # parity: users.show.groups
    it "saves, displays and removes the added group" do
      admin_user_page.visit(user)

      group_chooser = admin_user_page.custom_groups_chooser
      group_chooser.expand
      group_chooser.select_row_by_value(group.id)

      expect(admin_user_page).to have_custom_groups_save_button
      admin_user_page.save_custom_groups
      expect(admin_user_page).to have_no_custom_groups_save_button
      expect(admin_user_page).to have_custom_group(group.name)

      expect(GroupUser.exists?(user:, group:)).to eq(true)

      admin_user_page.visit(user)
      expect(admin_user_page).to have_custom_group(group.name)

      group_chooser = admin_user_page.custom_groups_chooser
      group_chooser.expand
      group_chooser.unselect_by_name(group.name)

      expect(admin_user_page).to have_custom_groups_save_button
      admin_user_page.save_custom_groups
      expect(admin_user_page).to have_no_custom_groups_save_button
      expect(admin_user_page).to have_no_custom_group(group.name)

      expect(GroupUser.exists?(user:, group:)).to eq(false)
    end
  end

  context "when logged in as a moderator" do
    fab!(:current_user, :moderator)

    context "when visiting a regular user's page" do
      fab!(:user)

      # parity: users.show.moderator.trust-level
      it "enables the trust level dropdown only when moderators_change_trust_levels is enabled" do
        SiteSetting.moderators_change_trust_levels = true
        admin_user_page.visit(user)

        expect(admin_user_page).to have_change_trust_level_dropdown_enabled

        SiteSetting.moderators_change_trust_levels = false
        admin_user_page.visit(user)

        expect(admin_user_page).to have_change_trust_level_dropdown_disabled
      end
    end
  end

  context "when navigating to a user's page from the list" do
    fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }

    # parity: users.show.groups-from-list
    it "displays the groups correctly" do
      admin_users_page.visit

      # navigate to the user page
      admin_users_page.user_row(user.id).username.click

      # ensure the automatic groups are displayed
      page.find(".admin-user__automatic-groups").has_text?("trust_level")
    end

    describe "with user action logs" do
      let(:staff_action_logs_page) { PageObjects::Pages::AdminStaffActionLogs.new }

      fab!(:user_a, :user)
      fab!(:user_a_silenced) do
        Fabricate(:user_history, action: UserHistory.actions[:silence_user], target_user: user_a)
      end
      fab!(:user_b, :user)
      fab!(:user_b_silenced) do
        Fabricate(:user_history, action: UserHistory.actions[:silence_user], target_user: user_b)
      end

      # Relates to
      # meta.discourse.org/t/-/387508
      # parity: users.show.action-logs
      it "refreshes the filter when navigating thought the action logs button" do
        admin_users_page.visit
        admin_users_page.user_row(user_a.id).username.click

        admin_user_page.click_action_logs_button
        expect(staff_action_logs_page).to have_log_row(user_a_silenced)
        expect(staff_action_logs_page).to have_no_log_row(user_b_silenced)

        page.go_back # navigate back to user page
        page.go_back # navigate back to user list

        admin_users_page.user_row(user_b.id).username.click
        admin_user_page.click_action_logs_button

        expect(staff_action_logs_page).to have_log_row(user_b_silenced)
        expect(staff_action_logs_page).to have_no_log_row(user_a_silenced)
      end
    end
  end
end
