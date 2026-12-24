# frozen_string_literal: true

RSpec.describe "User chat preferences" do
  fab!(:current_user, :user)

  let(:user_preferences_chat_page) { PageObjects::Pages::UserPreferencesChat.new }
  let(:emoji_picker) { PageObjects::Components::EmojiPicker.new }
  let(:chat) { PageObjects::Pages::Chat.new }
  let(:channel) { PageObjects::Pages::ChatChannel.new }
  let(:form) { PageObjects::Components::FormKit.new(".form-kit") }

  before do
    chat_system_bootstrap
    sign_in(current_user)
  end

  context "when chat disabled" do
    before { SiteSetting.chat_enabled = false }

    it "doesn’t show the tab" do
      visit("/my/preferences")

      expect(page).to have_css(".user-navigation-secondary")
      expect(page).to have_no_css(".user-nav__preferences-chat", visible: :all)
    end

    it "shows a not found page" do
      user_preferences_chat_page.visit

      expect(page).to have_content(I18n.t("page_not_found.title"))
    end
  end

  it "saves custom quick reactions and a separate sidebar mode" do
    user_preferences_chat_page.visit
    form.field("chat_quick_reaction_type").select("custom")

    custom_field = form.field("chat_quick_reactions_custom")
    expect(custom_field.component).to have_css(".emoji-picker-trigger", count: 3, wait: 5)

    reaction_buttons = custom_field.component.all("button.emoji-picker-trigger")
    expect(reaction_buttons.first.find("img")[:title]).to eq "heart"

    reaction_buttons.first.click
    emoji_picker.select_emoji(":sweat_smile:")
    expect(form.field("chat_quick_reactions_custom").component).to have_css(
      '.emoji-picker-trigger img[title="sweat_smile"]',
    )

    form.field("chat_separate_sidebar_mode").select("fullscreen")
    form.submit
    expect(page).to have_css(".save-controls .saved")
    user_preferences_chat_page.visit

    expect(
      form.field("chat_quick_reaction_type").component.find("input[type='radio'][value='custom']"),
    ).to be_checked

    custom_field = form.field("chat_quick_reactions_custom")
    reaction_buttons = custom_field.component.all("button.emoji-picker-trigger")
    expect(reaction_buttons.first.find("img")[:title]).to eq "sweat_smile"
    expect(form.field("chat_separate_sidebar_mode").value).to eq("fullscreen")
  end

  describe "chat interface" do
    fab!(:category_channel_1, :category_channel)
    fab!(:message_1) { Fabricate(:chat_message, chat_channel: category_channel_1) }

    before { category_channel_1.add(current_user) }

    it "sees expected quick-reactions on hover" do
      # save custom and look for reaction
      user_preferences_chat_page.visit
      form.field("chat_quick_reaction_type").select("custom")
      form.submit
      expect(page).to have_css(".save-controls .saved")

      chat.visit_channel(category_channel_1)
      channel.hover_message(message_1)

      expect(channel.find_quick_reaction("smile")).to be_present

      # save frequent and look for reaction
      user_preferences_chat_page.visit
      form.field("chat_quick_reaction_type").select("frequent")
      form.submit
      expect(page).to have_css(".save-controls .saved")

      chat.visit_channel(category_channel_1)
      channel.hover_message(message_1)

      expect(channel.find_quick_reaction("tada")).to be_present
    end
  end

  it "can select send shorcut sidebar mode" do
    user_preferences_chat_page.visit
    form.field("chat_send_shortcut").select("meta_enter")
    form.submit
    user_preferences_chat_page.visit

    expect(
      form.field("chat_send_shortcut").component.find("input[type='radio'][value='meta_enter']"),
    ).to be_checked
  end

  context "as an admin on another user's preferences" do
    fab!(:current_user, :admin)
    fab!(:user_1, :user)

    it "allows to change settings" do
      visit("/u/#{user_1.username}/preferences")
      find(".user-nav__preferences-chat", visible: :all).click

      expect(page).to have_current_path("/u/#{user_1.username}/preferences/chat")
    end
  end
end
