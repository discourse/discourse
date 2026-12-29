# frozen_string_literal: true

RSpec.describe "Visit channel" do
  fab!(:current_user, :user)
  fab!(:category_channel_1, :category_channel)
  fab!(:private_category_channel_1, :private_category_channel)
  fab!(:dm_channel_1) { Fabricate(:direct_message_channel, users: [current_user]) }
  fab!(:inaccessible_dm_channel_1, :direct_message_channel)

  let(:chat) { PageObjects::Pages::Chat.new }
  let(:sidebar_page) { PageObjects::Pages::ChatSidebar.new }
  let(:channel_page) { PageObjects::Pages::ChatChannel.new }
  let(:dialog) { PageObjects::Components::Dialog.new }

  before { chat_system_bootstrap(current_user) }

  context "when chat disabled" do
    before do
      SiteSetting.chat_enabled = false
      sign_in(current_user)
    end

    it "shows a not found page" do
      visit "/chat/c/-/#{category_channel_1.id}"

      expect(page).to have_content(I18n.t("page_not_found.title"))
    end
  end

  context "when chat enabled" do
    context "when anonymous" do
      it "redirects to homepage" do
        visit("/chat/c/-/#{category_channel_1.id}")

        expect(page).to have_current_path("/latest")
      end
    end

    context "when regular user" do
      before { sign_in(current_user) }

      it "shows errors for missing, inaccessible, and read-only channels and redirects when not allowed to chat" do
        restricted_category = Fabricate(:category, read_restricted: true)
        readonly_group_1 = Fabricate(:group, users: [current_user])
        readonly_category_channel_1 = Fabricate(:category_channel, chatable: restricted_category)
        Fabricate(:chat_message, chat_channel: readonly_category_channel_1)
        Fabricate(
          :category_group,
          category: restricted_category,
          group: readonly_group_1,
          permission_type: CategoryGroup.permission_types[:readonly],
        )

        visit("/chat/c/-/999")
        expect(page).to have_content("Not Found") # this is not a translated key

        visit("/chat/c/-/#{category_channel_1.id}/-999")
        expect(page).to have_content(I18n.t("not_found"))

        visit("/chat/c/-/#{private_category_channel_1.id}")
        expect(page).to have_content(I18n.t("invalid_access"))

        visit("/chat/c/-/#{inaccessible_dm_channel_1.id}")
        expect(page).to have_content(I18n.t("invalid_access"))

        chat.visit_channel(readonly_category_channel_1)
        expect(page).to have_content(I18n.t("invalid_access"))

        SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:staff]
        visit("/chat/c/-/#{category_channel_1.id}")
        expect(page).to have_current_path("/latest")
      end

      context "when current user is not member of the channel" do
        fab!(:message_1) { Fabricate(:chat_message, chat_channel: category_channel_1) }
        fab!(:thread) do
          Fabricate(
            :chat_thread,
            channel: category_channel_1,
            original_message: message_1,
            with_replies: 1,
          )
        end
        fab!(:dm_message_1) { Fabricate(:chat_message, chat_channel: dm_channel_1) }

        before do
          category_channel_1.update!(threading_enabled: true, last_message: message_1)
          thread.update_last_message_id!
          dm_channel_1.membership_for(current_user).destroy!
        end

        it "previews category channels, allows joining from threads, and enables the DM composer" do
          chat.visit_channel(category_channel_1)

          expect(page).to have_content(category_channel_1.name)
          expect(channel_page.messages).to have_message(id: message_1.id)
          expect(page).to have_content(I18n.t("js.chat.channel_settings.join"))

          chat.visit_thread(thread)

          expect(page).to have_css(".toggle-channel-membership-button.-join", count: 1)

          chat.visit_channel(dm_channel_1)

          expect(channel_page.messages).to have_message(id: dm_message_1.id)
          expect(channel_page.composer).to be_enabled
        end
      end

      context "when current user is member of the channel" do
        fab!(:message_1) { Fabricate(:chat_message, chat_channel: category_channel_1) }

        before { category_channel_1.add(current_user) }

        it "opens canonical category and DM URLs without join prompts and renders header emojis" do
          dm_message_1 = Fabricate(:chat_message, chat_channel: dm_channel_1, user: current_user)
          other_user = Fabricate(:user)
          group_dm_channel =
            Fabricate(
              :direct_message_channel,
              users: [current_user, other_user, Fabricate(:user)],
              group: true,
              name: "test :heart:",
            )

          visit("/chat/c/-/#{category_channel_1.id}")

          expect(page).to have_current_path(
            "/chat/c/#{category_channel_1.slug}/#{category_channel_1.id}",
          )
          expect(page).to have_content(category_channel_1.name)
          expect(channel_page.messages).to have_message(id: message_1.id)
          expect(page).to have_no_content(I18n.t("js.chat.channel_settings.join_channel"))

          visit("/chat/c/-/#{dm_channel_1.id}")

          expect(page).to have_current_path(
            "/chat/c/#{Slug.for(dm_channel_1.title(current_user))}/#{dm_channel_1.id}",
          )
          expect(channel_page.messages).to have_message(id: dm_message_1.id)
          expect(page).to have_no_content(I18n.t("js.chat.channel_settings.join_channel"))

          chat.visit_channel(group_dm_channel)

          expect(page.find(".c-navbar__channel-title")).to have_content("test")
          expect(page.find(".c-navbar__channel-title")).to have_no_content(":heart:")
          expect(page.find(".c-navbar__channel-title")).to have_css("img.emoji[title='heart']")
        end

        context "when visiting a specific channel message ID then navigating to another channel" do
          fab!(:early_message) { Fabricate(:chat_message, chat_channel: category_channel_1) }
          fab!(:newer_messages) do
            Fabricate.times(
              Chat::MessagesQuery::FUTURE_MESSAGE_LIMIT + 1,
              :chat_message,
              chat_channel: category_channel_1,
              user: early_message.user,
            )
          end
          fab!(:other_channel) do
            Fabricate(:category_channel, chatable: category_channel_1.chatable)
          end
          fab!(:other_channel_message) { Fabricate(:chat_message, chat_channel: other_channel) }

          before do
            category_channel_1.update!(last_message: newer_messages.last)
            other_channel.update!(last_message: other_channel_message)
            other_channel.add(current_user)
          end

          it "does not error" do
            visit(early_message.url)
            expect(channel_page).to have_no_loading_skeleton
            expect(channel_page.messages).to have_message(id: early_message.id)
            sidebar_page.open_channel(other_channel)
            expect(dialog).to be_closed
            expect(channel_page.messages).to have_message(id: other_channel_message.id)
          end
        end
      end
    end
  end
end
