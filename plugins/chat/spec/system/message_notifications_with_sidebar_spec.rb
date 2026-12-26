# frozen_string_literal: true

RSpec.describe "Message notifications - with sidebar" do
  fab!(:current_user, :user)

  before do
    SiteSetting.navigation_menu = "sidebar"
    chat_system_bootstrap
  end

  let(:sidebar) { PageObjects::Pages::ChatSidebar.new }
  let(:header) { PageObjects::Components::Chat::Header.new }

  def create_message(text: nil, channel: nil, thread: nil, creator:)
    result =
      Chat::CreateMessage.call(
        guardian: creator.guardian,
        params: {
          chat_channel_id: (channel || thread.channel).id,
          thread_id: thread&.id,
          message: text || fake_chat_message,
        },
        options: {
          process_inline: true,
        },
      )
    service_failed!(result) if result.failure?
    result.message_instance
  end

  context "as a user" do
    before { sign_in(current_user) }

    context "when on homepage" do
      context "with public channel" do
        fab!(:channel_1, :category_channel)
        fab!(:user_1, :user)

        before { channel_1.add(user_1) }

        context "when not member of the channel" do
          context "when a message is created" do
            it "doesn't show anything" do
              visit("/")
              create_message(channel: channel_1, creator: user_1)

              expect(header).to have_open_chat_button
              expect(sidebar).to have_no_channel(channel_1)
              expect(page).to have_no_css(".chat-header-icon .chat-channel-unread-indicator")
            end
          end
        end

        context "when member of the channel" do
          before { channel_1.add(current_user) }

          context "when user is in DnD" do
            fab!(:dnd) do
              Fabricate(
                :do_not_disturb_timing,
                user: current_user,
                starts_at: 1.week.ago,
                ends_at: 1.week.from_now,
              )
            end

            it "doesn’t show indicator in header" do
              visit("/")
              create_message(channel: channel_1, creator: user_1)

              expect(page).to have_css(".do-not-disturb-background")
              expect(header).to have_open_chat_button
              expect(sidebar).to have_unread_channel(channel_1)
              expect(page).to have_no_css(".chat-header-icon .chat-channel-unread-indicator")
            end
          end

          context "when channel is muted" do
            before { channel_1.membership_for(current_user).update!(muted: true) }

            context "when a message is created" do
              it "doesn't show anything" do
                visit("/")
                create_message(channel: channel_1, creator: user_1)

                expect(header).to have_open_chat_button
                expect(sidebar).to have_channel(channel_1)
                expect(page).to have_no_css(".chat-header-icon .chat-channel-unread-indicator")
                expect(sidebar).to have_no_unread_channel(channel_1)
              end
            end
          end

          context "when user chat_header_indicator_preference is set to 'never'" do
            before do
              current_user.user_option.update!(
                chat_header_indicator_preference:
                  UserOption.chat_header_indicator_preferences[:never],
              )
            end

            context "when a message is created" do
              it "doesn't show any indicator on chat-header-icon" do
                visit("/")
                create_message(channel: channel_1, creator: user_1)

                expect(header).to have_open_chat_button
                expect(sidebar).to have_unread_channel(channel_1)

                expect(page).to have_no_css(".chat-header-icon .chat-channel-unread-indicator")
              end
            end
          end

          context "when user chat_header_indicator_preference is set to 'dm_and_mentions'" do
            before do
              current_user.user_option.update!(
                chat_header_indicator_preference:
                  UserOption.chat_header_indicator_preferences[:dm_and_mentions],
              )
            end

            context "when a message is created" do
              it "doesn't show any indicator on chat-header-icon" do
                visit("/")
                create_message(channel: channel_1, creator: user_1)

                expect(header).to have_open_chat_button
                expect(sidebar).to have_unread_channel(channel_1)

                expect(page).to have_no_css(
                  ".chat-header-icon .chat-channel-unread-indicator.-urgent",
                )
              end
            end

            context "when a message with a mention is created" do
              it "does show an indicator on chat-header-icon" do
                Jobs.run_immediately!
                visit("/")
                create_message(
                  text: "hey what's going on @#{current_user.username}?",
                  channel: channel_1,
                  creator: user_1,
                )

                expect(page).to have_css(".chat-header-icon .chat-channel-unread-indicator.-urgent")
              end
            end
          end

          context "when a message is created" do
            it "correctly renders notifications" do
              visit("/")
              create_message(channel: channel_1, creator: user_1)

              expect(page).to have_css(".chat-header-icon .chat-channel-unread-indicator", text: "")
              expect(page).to have_css(".sidebar-row.channel-#{channel_1.id} .unread")
            end
          end

          context "when a message with mentions is created" do
            it "correctly renders notifications" do
              Jobs.run_immediately!
              visit("/")
              create_message(
                channel: channel_1,
                creator: user_1,
                text: "hello @#{current_user.username} what's up?",
              )

              expect(page).to have_css(
                ".chat-header-icon .chat-channel-unread-indicator.-urgent",
                text: "1",
              )
              expect(page).to have_css(".sidebar-row.channel-#{channel_1.id} .icon.urgent")
            end
          end
        end
      end

      context "when a new direct message channel is created" do
        fab!(:other_user, :user)
        let!(:chat_sidebar) { PageObjects::Components::Chat::Sidebar.new }

        it "shows the channel in the sidebar without reload" do
          visit("/")

          expect(chat_sidebar).to have_start_new_dm

          result =
            Chat::CreateDirectMessageChannel.call(
              guardian: other_user.guardian,
              params: {
                target_usernames: [current_user.username],
              },
            )
          service_failed!(result) if result.failure?

          dm_channel = result.channel

          create_message(channel: dm_channel, creator: other_user)

          expect(chat_sidebar).to have_direct_message_channel(dm_channel, mention: true)
          expect(chat_sidebar).to have_no_start_new_dm
        end
      end
    end
  end
end
