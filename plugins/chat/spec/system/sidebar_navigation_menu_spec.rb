# frozen_string_literal: true

RSpec.describe "Sidebar navigation menu" do
  let(:sidebar_page) { PageObjects::Pages::ChatSidebar.new }
  fab!(:current_user, :user)

  let(:signed_in_user) { current_user }
  let(:sidebar) { PageObjects::Components::NavigationMenu::Sidebar.new }

  before do
    SiteSetting.navigation_menu = "sidebar"
    chat_system_bootstrap

    sign_in(signed_in_user)
  end

  context "when displaying public and direct message channels" do
    fab!(:channel_1) { Fabricate(:chat_channel, description: "<script>alert('hello')</script>") }
    fab!(:group_1, :group)
    fab!(:private_channel_1) { Fabricate(:private_category_channel, group: group_1) }
    fab!(:emoji_channel) { Fabricate(:chat_channel, name: "test :heart:") }
    fab!(:muted_channel, :chat_channel)
    fab!(:other_user, :user)
    fab!(:dm_channel_1) { Fabricate(:direct_message_channel, users: [current_user, other_user]) }
    fab!(:user_1) { Fabricate(:user, username: "zoesmith") }
    fab!(:user_2) { Fabricate(:user, username: "alansmith") }
    fab!(:group_dm_channel) do
      Fabricate(:direct_message_channel, users: [current_user, user_1, user_2])
    end
    fab!(:named_group_dm_channel) do
      Fabricate(
        :direct_message_channel,
        users: [current_user, user_1, user_2],
        name: "test :heart:",
      )
    end
    fab!(:malicious_user, :user)
    fab!(:malicious_dm_channel) do
      Fabricate(:direct_message_channel, users: [current_user, malicious_user])
    end

    before do
      SiteSetting.enable_user_status = true
      channel_1.add(current_user)
      group_1.add(current_user)
      private_channel_1.add(current_user)
      emoji_channel.add(current_user)
      Fabricate(
        :user_chat_channel_membership,
        user: current_user,
        chat_channel: muted_channel,
        muted: true,
      )
      other_user.set_status!("online", "heart")
      malicious_user.username = "<script>alert('hello')</script>"
      # Use an uploaded avatar to avoid a letter_avatar request with the
      # malicious username (which contains `/` and breaks URL routing)
      malicious_user.uploaded_avatar_id = Fabricate(:image_upload).id
      malicious_user.save!(validate: false)
    end

    it "renders public channel icons, badges, emojis, muted state, escaped descriptions, and DM labels" do
      SiteSetting.external_system_avatars_url = ""

      visit("/")

      section = sidebar_page.channels_section
      expect(section).to have_css(
        ".sidebar-section-header-text",
        text: I18n.t("js.chat.chat_channels").upcase,
      )
      expect(section).to have_css(
        ".sidebar-section-link[data-link-name='#{channel_1.slug}'] .sidebar-section-link-prefix svg.prefix-icon.d-icon-d-chat",
      )
      expect(section).to have_link(channel_1.name, href: channel_1.relative_url)

      channel_link = section.find(".sidebar-section-link[data-link-name='#{channel_1.slug}']")
      expect(channel_link["title"]).to eq("<script>alert('hello')</script>")
      expect(channel_link).to have_no_css("script")

      expect(section).to have_css(
        ".sidebar-section-link[data-link-name='#{private_channel_1.slug}'] .sidebar-section-link-prefix svg.prefix-badge.d-icon-lock",
      )
      expect(section).to have_css(
        ".sidebar-section-link[data-link-name='#{emoji_channel.slug}'] .emoji",
      )
      expect(section).to have_css(
        ".sidebar-section-link[data-link-name='#{muted_channel.slug}'].sidebar-section-link--muted",
      )

      dm_link = sidebar_page.dms_section.find("a.sidebar-section-link.channel-#{dm_channel_1.id}")
      expect(dm_link).to have_content(other_user.username)
      expect(dm_link.find(".sidebar-section-link-prefix img")["src"]).to include(
        other_user.username,
      )
      expect(dm_link).to have_css(".user-status-message")

      expect(
        sidebar_page.dms_section.find(
          "a.sidebar-section-link.channel-#{group_dm_channel.id} .sidebar-section-link-content-text",
        ),
      ).to have_content("alansmith, zoesmith")
      expect(
        sidebar_page.dms_section.find(
          "a.sidebar-section-link.channel-#{named_group_dm_channel.id} .sidebar-section-link-content-text",
        ),
      ).to have_content("test ❤")

      malicious_link =
        sidebar_page.dms_section.find("a.sidebar-section-link.channel-#{malicious_dm_channel.id}")
      expect(malicious_link["title"]).to eq("Chat with <script>alert('hello')</script>")
      expect(malicious_link).to have_text("<script>alert('hello')</script>")
      expect(malicious_link).to have_no_css("script")
    end
  end

  context "when the channel has an emoji and emoji are disabled" do
    fab!(:channel_1, :chat_channel)

    before do
      channel_1.add(current_user)
      channel_1.update!(emoji: "spiral_calendar")
      SiteSetting.enable_emoji = false
    end

    it "falls back to the hash icon prefix" do
      visit("/")

      link = ".sidebar-section-link[data-link-name='#{channel_1.slug}']"
      expect(sidebar_page.channels_section).to have_css(
        "#{link} .sidebar-section-link-prefix svg.prefix-icon.d-icon-d-chat",
      )
      expect(sidebar_page.channels_section).to have_no_css("#{link} .prefix-emoji")
      expect(sidebar_page.channels_section).to have_no_content(":spiral_calendar:")
    end
  end

  context "as admin" do
    fab!(:admin)
    fab!(:channel_1, :chat_channel)
    let(:signed_in_user) { admin }

    it "has back to forum button which leads to forum homepage" do
      visit("/chat/c/#{channel_1.slug}/#{channel_1.id}")
      page.find("li[data-list-item-name='everything'] a").click

      visit("/admin")

      sidebar.click_back_to_forum

      expect(page).to have_current_path("/")
    end
  end
end
