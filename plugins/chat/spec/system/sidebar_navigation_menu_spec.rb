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

  context "when displaying the public channels section" do
    fab!(:channel_1, :chat_channel)

    before { channel_1.add(current_user) }

    it "shows the channels section title and links to the channel with the default icon" do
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
    end

    context "when the channel has an emoji and emoji are disabled" do
      before do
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

    context "when the category is private" do
      fab!(:group_1, :group)
      fab!(:private_channel_1) { Fabricate(:private_category_channel, group: group_1) }
      fab!(:group_membership) { group_1.add(current_user) }
      fab!(:channel_membership) { private_channel_1.add(current_user) }

      it "has a lock badge" do
        visit("/")

        expect(sidebar_page.channels_section).to have_css(
          ".sidebar-section-link[data-link-name='#{private_channel_1.slug}'] .sidebar-section-link-prefix svg.prefix-badge.d-icon-lock",
        )
      end
    end

    context "when the channel has an emoji in the title" do
      fab!(:channel_1) { Fabricate(:chat_channel, name: "test :heart:") }

      before { channel_1.add(current_user) }

      it "unescapes the emoji" do
        visit("/")

        expect(sidebar_page.channels_section).to have_css(
          ".sidebar-section-link[data-link-name='#{channel_1.slug}'] .emoji",
        )
      end
    end

    context "when the channel is muted" do
      fab!(:channel_2, :chat_channel)

      fab!(:muted_membership) do
        Fabricate(
          :user_chat_channel_membership,
          user: current_user,
          chat_channel: channel_2,
          muted: true,
        )
      end

      it "has a muted class" do
        visit("/")

        expect(sidebar_page.channels_section).to have_css(
          ".sidebar-section-link[data-link-name='#{channel_2.slug}'].sidebar-section-link--muted",
        )
      end
    end

    context "when channel description contains malicious content" do
      before { channel_1.update!(description: "<script>alert('hello')</script>") }

      it "uses it as plain text in the title attribute" do
        visit("/")

        link =
          sidebar_page.channels_section.find(
            ".sidebar-section-link[data-link-name='#{channel_1.slug}']",
          )
        expect(link["title"]).to eq("<script>alert('hello')</script>")
        expect(link).to have_no_css("script")
      end
    end
  end

  context "when displaying the direct message channels section" do
    context "when the channel has two participants" do
      fab!(:other_user, :user)
      fab!(:dm_channel_1) { Fabricate(:direct_message_channel, users: [current_user, other_user]) }

      it "labels the direct message with the other participant's username and avatar" do
        visit("/")

        link = sidebar_page.dms_section.find("a.sidebar-section-link:nth-child(1)")
        expect(link).to have_content(other_user.username)
        expect(link.find(".sidebar-section-link-prefix img")["src"]).to include(other_user.username)
      end

      context "when other user has status" do
        before do
          SiteSetting.enable_user_status = true
          other_user.set_status!("online", "heart")
        end

        it "displays the status" do
          visit("/")

          expect(sidebar_page.dms_section.find("a.sidebar-section-link:nth-child(1)")).to have_css(
            ".user-status-message",
          )
        end
      end
    end

    context "when channel has more than 2 participants" do
      fab!(:user_1) { Fabricate(:user, username: "zoesmith") }
      fab!(:user_2) { Fabricate(:user, username: "alansmith") }
      fab!(:dm_channel_1) do
        Fabricate(:direct_message_channel, users: [current_user, user_1, user_2])
      end

      it "displays all participants names in alphabetical order" do
        visit("/")
        expect(
          sidebar_page.dms_section.find(
            "a.sidebar-section-link:nth-child(1) .sidebar-section-link-content-text",
          ),
        ).to have_content(
          I18n.t(
            "chat.channel.dm_title.multi_user",
            comma_separated_usernames: %w[alansmith zoesmith].join(I18n.t("word_connector.comma")),
          ),
        )
      end

      context "when the group DM has an emoji in the title" do
        before { dm_channel_1.update!(name: "test :heart:") }

        it "converts the emoji" do
          visit("/")

          expect(
            sidebar_page.dms_section.find(
              "a.sidebar-section-link:nth-child(1) .sidebar-section-link-content-text",
            ),
          ).to have_content("test ❤")
        end
      end
    end

    context "when username contains malicious content" do
      fab!(:other_user, :user)
      fab!(:dm_channel_1) { Fabricate(:direct_message_channel, users: [current_user, other_user]) }

      before do
        other_user.username = "<script>alert('hello')</script>"
        # Use an uploaded avatar to avoid a letter_avatar request with the
        # malicious username (which contains `/` and breaks URL routing)
        other_user.uploaded_avatar_id = Fabricate(:image_upload).id
        other_user.save!(validate: false)
      end

      it "uses it as plain text in the link and title attribute" do
        visit("/")

        link = sidebar_page.dms_section.find(".channel-#{dm_channel_1.id}")
        expect(link["title"]).to eq(
          I18n.t(
            "js.chat.placeholder_users",
            commaSeparatedNames:
              I18n.t(
                "chat.channel.dm_title.multi_user",
                comma_separated_usernames: "<script>alert('hello')</script>",
              ),
          ),
        )
        expect(link).to have_text("<script>alert('hello')</script>")
        expect(link).to have_no_css("script")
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
end
