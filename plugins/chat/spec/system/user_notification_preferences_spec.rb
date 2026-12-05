# frozen_string_literal: true

RSpec.describe "User notification preferences | Chat notifications" do
  with_select_controls(false)

  fab!(:current_user, :user)

  before do
    chat_system_bootstrap
    sign_in(current_user)
  end

  def visit_notifications
    page.visit("/my/preferences/notifications")
  end

  def combo(selector)
    PageObjects::Components::SelectKit.new(selector)
  end

  def save
    find(".save-changes").click
    expect(page).to have_css(".saved")
  end

  context "when chat is disabled site-wide" do
    before { SiteSetting.chat_enabled = false }

    it "does not render the chat notifications section" do
      visit_notifications

      expect(page).to have_css(".control-group.notifications")
      expect(page).to have_no_css(".control-group.chat-notifications")
    end
  end

  context "when the user has disabled chat" do
    before { current_user.user_option.update!(chat_enabled: false) }

    it "does not render the chat notifications section" do
      visit_notifications

      expect(page).to have_css(".control-group.notifications")
      expect(page).to have_no_css(".control-group.chat-notifications")
    end
  end

  it "previews the selected sound and persists the sound and header settings" do
    visit_notifications

    expect(page).to have_css(".control-group.chat-notifications")
    expect(page).to have_no_css(".chat-sound-preview")

    combo(".chat-sound").expand
    combo(".chat-sound").select_row_by_value("retro")
    expect(page).to have_css(".chat-sound-preview")

    combo(".chat-header-indicator-preference").expand
    combo(".chat-header-indicator-preference").select_row_by_value("dm_and_mentions")

    save
    visit_notifications

    expect(combo(".chat-header-indicator-preference").value).to eq("dm_and_mentions")
    expect(combo(".chat-sound").value).to eq("retro")
    expect(page).to have_css(".chat-sound-preview")

    combo(".chat-sound").expand
    combo(".chat-sound").select_row_by_name("None")
    expect(page).to have_no_css(".chat-sound-preview")
  end

  it "can toggle and persist ignore channel-wide mentions" do
    current_user.user_option.update!(ignore_channel_wide_mention: false)
    visit_notifications

    find(".pref-chat-ignore-channel-wide-mention input[type=checkbox]").click
    save
    visit_notifications

    expect(page).to have_css(".pref-chat-ignore-channel-wide-mention input[type=checkbox]:checked")
    expect(current_user.reload.user_option.ignore_channel_wide_mention).to eq(true)
  end
end
