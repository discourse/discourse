# frozen_string_literal: true

RSpec.describe "Channel - Info - Settings page" do
  fab!(:current_user, :user)
  fab!(:channel_1, :category_channel)

  let(:chat_page) { PageObjects::Pages::Chat.new }
  let(:toasts) { PageObjects::Components::Toasts.new }
  let(:channel_settings_page) { PageObjects::Pages::ChatChannelSettings.new }

  before do
    chat_system_bootstrap(current_user)
    sign_in(current_user)
  end

  context "when visiting from browse page" do
    context "when clicking back button" do
      it "redirects to browse page" do
        chat_page.visit_browse
        find(".c-navbar__back-button").click

        expect(page).to have_current_path("/chat/browse/open")
      end
    end
  end

  context "when visiting from channel page" do
    context "when clicking back button" do
      it "redirects to channel page" do
        chat_page.visit_channel(channel_1)
        find(".c-navbar__channel-title").click
        find(".c-navbar__back-button").click

        expect(page).to have_current_path(chat.channel_path(channel_1.slug, channel_1.id))
      end
    end
  end

  context "as unauthorized user" do
    before { SiteSetting.chat_allowed_groups = Fabricate(:group).id }

    it "redirects to home page" do
      chat_page.visit_channel_settings(channel_1)

      expect(page).to have_current_path("/latest")
    end
  end

  context "as not allowed to see the channel" do
    fab!(:channel_1, :private_category_channel)

    it "redirects to browse page" do
      chat_page.visit_channel_settings(channel_1)

      expect(page).to have_current_path("/chat/browse/open")
    end
  end

  context "as not member of channel" do
    it "shows settings page" do
      chat_page.visit_channel_settings(channel_1)

      expect(page).to have_current_path("/chat/c/#{channel_1.slug}/#{channel_1.id}/info/settings")
    end
  end

  context "as scoped category manager" do
    fab!(:admin)

    before do
      SiteSetting.enable_category_moderation_acl = true
      AccessControlList::Apply.call(
        guardian: admin.guardian,
        params: {
          acl_target_type: "Category",
          acl_target_id: channel_1.chatable.id,
          acl_entries: [
            {
              type: :user,
              id: current_user.id,
              permission: Category::ACL_PERMISSIONS.manage_private_spaces,
              apply_to_children: false,
            },
          ],
          source: "core",
          initial_owner_user_id: Discourse::SYSTEM_USER_ID,
        },
      )
      channel_1.add(current_user)
    end

    it "edits ordinary metadata and hides staff-only controls" do
      chat_page.visit_channel_settings(channel_1)
      form = channel_settings_page.channel_form

      expect(form).to have_field_with_name("name")
      expect(form).to have_no_field_with_name("auto_join_users")
      expect(form).to have_no_field_with_name("allow_channel_wide_mentions")
      expect(form).to have_no_field_with_name("threading_enabled")
      expect(page).to have_no_css(".archive-btn, .close-btn, .open-btn")

      form.field("name").fill_in(with: "Renamed channel")
      form.submit

      expect(toasts).to have_success(I18n.t("js.saved"))
      expect(channel_1.reload.name).to eq("Renamed channel")
    end

    it "can delete the channel" do
      chat_page.visit_channel_settings(channel_1)

      click_button(I18n.t("js.chat.channel_settings.delete_channel"))
      fill_in("channel-delete-confirm-name", with: channel_1.title)
      find_button("chat-confirm-delete-channel", disabled: false).click

      expect(page).to have_content(I18n.t("js.chat.channel_delete.process_started"))
    end
  end

  context "as regular user of channel" do
    before { channel_1.add(current_user) }

    it "shows read-only channel info without admin controls" do
      chat_page.visit_channel_settings(channel_1)

      expect(page).to have_current_path("/chat/c/#{channel_1.slug}/#{channel_1.id}/info/settings")
      expect(page.find(".badge-category__name")).to have_content(channel_1.chatable.name)
      expect(page.find(".c-channel-settings__name")).to have_content(channel_1.title)
      expect(page.find(".c-channel-settings__slug")).to have_content(channel_1.slug)
      expect(channel_settings_page.channel_form).to have_no_field_with_name("name")
      expect(channel_settings_page.channel_form).to have_no_field_with_name(
        "allow_channel_wide_mentions",
      )
      expect(page).to have_no_css(".c-channel-settings__channel-form button[type='submit']")
    end

    it "escapes channel title" do
      channel_1.update!(name: "<script>alert('hello')</script>")
      chat_page.visit_channel_settings(channel_1)

      expect(page.find(".c-channel-settings__name")["innerHTML"].strip).to eq(
        "&lt;script&gt;alert('hello')&lt;/script&gt;",
      )
      expect(page.find(".chat-channel-name__label")["innerHTML"].strip).to include(
        "&lt;script&gt;alert('hello')&lt;/script&gt;",
      )
    end

    it "can mute channel" do
      chat_page.visit_channel_preferences(channel_1)
      membership = channel_1.membership_for(current_user)

      expect {
        channel_settings_page.notification_form.field("mute").select("until_unmuted")

        expect(toasts).to have_success(I18n.t("js.saved"))
      }.to change { membership.reload.muted }.from(false).to(true)

      expect(membership.muted_until).to be_nil
    end

    it "changes the notification level and then sets a timed mute" do
      chat_page.visit_channel_preferences(channel_1)
      membership = channel_1.membership_for(current_user)
      form = channel_settings_page.notification_form

      expect(form.field("notification_level")).to have_value("mention")
      expect(form.field("mute")).to have_value("off")
      expect {
        form.field("notification_level").select("never")

        expect(toasts).to have_success(I18n.t("js.saved"))
      }.to change { membership.reload.notification_level }.from("mention").to("never")

      toasts.close_button.click
      expect(toasts).to have_no_message

      expect(form.field("mute")).to have_value("off")
      expect {
        form.field("mute").select("8_hours")

        expect(toasts).to have_success(I18n.t("js.saved"))
        expect(form.field("mute")).to have_value("current")
      }.to change { membership.reload.muted }.from(false).to(true)

      expect(membership.muted_until).to be_within(1.minute).of(8.hours.from_now)
      expect(membership.notification_level).to eq("never")
    end

    it "can unmute a channel muted for a duration" do
      membership = channel_1.membership_for(current_user)
      membership.update!(muted: true, muted_until: 1.hour.from_now)

      chat_page.visit_channel_preferences(channel_1)
      channel_settings_page.notification_form.field("mute").select("off")

      expect(toasts).to have_success(I18n.t("js.saved"))
      expect(membership.reload).to have_attributes(muted: false, muted_until: nil)
    end

    it "can unfollow channel" do
      membership = channel_1.membership_for(current_user)

      chat_page.visit_channel_settings(channel_1)
      click_button(I18n.t("js.chat.channel_settings.leave_channel"))

      expect(page).to have_current_path("/chat/browse/open")
      expect(membership.reload.following).to eq(false)
    end

    context "when group channel" do
      fab!(:channel_1) do
        Fabricate(:direct_message_channel, group: true, users: [current_user, Fabricate(:user)])
      end

      before { channel_1.add(current_user) }

      it "can leave channel" do
        membership = channel_1.membership_for(current_user)

        chat_page.visit_channel_settings(channel_1)
        click_button(I18n.t("js.chat.channel_settings.leave_channel"))

        expect(page).to have_current_path("/chat/browse/open")
        expect(Chat::UserChatChannelMembership.exists?(membership.id)).to eq(false)
        expect(
          channel_1.chatable.direct_message_users.where(user_id: current_user.id).exists?,
        ).to eq(false)
      end
    end

    context "when direct message channel" do
      fab!(:channel_1) do
        Fabricate(:direct_message_channel, users: [current_user, Fabricate(:user)])
      end

      before { channel_1.add(current_user) }

      it "can toggle threading" do
        chat_page.visit_channel_settings(channel_1)

        expect {
          channel_settings_page.channel_form.field("threading_enabled").toggle
          channel_settings_page.channel_form.submit

          expect(toasts).to have_success(I18n.t("js.saved"))
        }.to change { channel_1.reload.threading_enabled }.from(false).to(true)
      end
    end
  end

  context "as staff" do
    fab!(:current_user, :admin)

    before { channel_1.add(current_user) }

    it "can edit the channel name and description" do
      chat_page.visit_channel_settings(channel_1)
      form = channel_settings_page.channel_form

      expect(form.field("name")).to have_value(channel_1.title)

      expect(page).to have_current_path("/chat/c/#{channel_1.slug}/#{channel_1.id}/info/settings")
      form.field("name").fill_in("A new name")
      form.field("description").fill_in("A new description")
      form.submit

      expect(toasts).to have_success(I18n.t("js.saved"))
      expect(channel_1.reload).to have_attributes(
        name: "A new name",
        description: "A new description",
      )
    end

    it "can edit slug" do
      chat_page.visit_channel_settings(channel_1)
      form = channel_settings_page.channel_form

      expect(form.field("slug")).to have_value(channel_1.slug)

      form.field("slug").fill_in("gonzo-slug")
      form.submit

      expect(page).to have_current_path("/chat/c/gonzo-slug/#{channel_1.id}/info/settings")
    end

    it "can clear the slug to use the autogenerated version based on the name" do
      channel_1.update!(name: "test channel")
      chat_page.visit_channel_settings(channel_1)
      form = channel_settings_page.channel_form

      form.field("slug").fill_in("")

      expect(page).to have_css(
        ".c-channel-settings__channel-form [data-name='slug'] input[placeholder='test-channel']",
      )

      form.submit

      expect(page).to have_current_path("/chat/c/test-channel/#{channel_1.id}/info/settings")
    end

    it "can edit emoji" do
      chat_page.visit_channel_settings(channel_1)

      channel_settings_page.select_emoji("wink")
      channel_settings_page.channel_form.submit

      expect(page).to have_css(".chat-channel-title .emoji[title='wink']")
    end

    it "can clear the emoji to restore the default chat icon" do
      channel_1.update!(emoji: "smile")
      chat_page.visit_channel_settings(channel_1)

      expect(page.find(".chat-channel-title .emoji")["title"]).to eq("smile")

      channel_settings_page.reset_emoji
      channel_settings_page.channel_form.submit

      expect(page).to have_no_selector(".chat-channel-title .emoji")
      expect(page).to have_selector(".chat-channel-title .d-icon-d-chat")
    end

    it "can change auto join setting" do
      chat_page.visit_channel_settings(channel_1)

      expect {
        channel_settings_page.channel_form.field("auto_join_users").toggle
        channel_settings_page.channel_form.submit
        find("#dialog-holder .btn-primary").click

        expect(toasts).to have_success(I18n.t("js.saved"))
      }.to change { channel_1.reload.auto_join_users }.from(false).to(true)
    end

    it "can disable channel-wide mentions and enable threading" do
      chat_page.visit_channel_settings(channel_1)
      form = channel_settings_page.channel_form

      expect {
        form.field("allow_channel_wide_mentions").toggle
        form.submit

        expect(toasts).to have_success(I18n.t("js.saved"))
      }.to change { channel_1.reload.allow_channel_wide_mentions }.from(true).to(false)

      toasts.close_button.click
      expect(toasts).to have_no_message

      expect {
        form.field("threading_enabled").toggle
        form.submit

        expect(toasts).to have_success(I18n.t("js.saved"))
      }.to change { channel_1.reload.threading_enabled }.from(false).to(true)
    end

    it "can close channel" do
      chat_page.visit_channel_settings(channel_1)

      expect {
        click_button(I18n.t("js.chat.channel_settings.close_channel"))
        find("#chat-channel-toggle-btn").click

        expect(page).to have_content(I18n.t("js.chat.channel_status.closed_header"))
      }.to change { channel_1.reload.status }.from("open").to("closed")
    end

    it "can delete channel" do
      chat_page.visit_channel_settings(channel_1)

      click_button(I18n.t("js.chat.channel_settings.delete_channel"))
      fill_in("channel-delete-confirm-name", with: channel_1.title + "wrong")
      expect(page).to have_button("chat-confirm-delete-channel", disabled: true)

      fill_in("channel-delete-confirm-name", with: channel_1.title)
      find_button("chat-confirm-delete-channel", disabled: false).click
      expect(page).to have_content(I18n.t("js.chat.channel_delete.process_started"))
    end
  end
end
