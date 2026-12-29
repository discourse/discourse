# frozen_string_literal: true

RSpec.describe "React to message" do
  fab!(:current_user) { Fabricate(:user, group_ids: [Group::AUTO_GROUPS[:trust_level_1]]) }
  fab!(:other_user) { Fabricate(:user, group_ids: [Group::AUTO_GROUPS[:trust_level_1]]) }
  fab!(:category_channel_1, :category_channel)
  fab!(:message_1) { Fabricate(:chat_message, chat_channel: category_channel_1) }

  let(:chat) { PageObjects::Pages::Chat.new }
  let(:channel) { PageObjects::Pages::ChatChannel.new }

  before do
    chat_system_bootstrap
    category_channel_1.add(current_user)
    category_channel_1.add(other_user)
  end

  context "when desktop" do
    context "with reactions, pickers, and filtering" do
      fab!(:another_user) { Fabricate(:user, group_ids: [Group::AUTO_GROUPS[:trust_level_1]]) }
      fab!(:message_2) { Fabricate(:chat_message, chat_channel: category_channel_1) }
      fab!(:message_3) { Fabricate(:chat_message, chat_channel: category_channel_1) }
      fab!(:message_4) { Fabricate(:chat_message, chat_channel: category_channel_1) }
      fab!(:message_5) { Fabricate(:chat_message, chat_channel: category_channel_1) }

      before do
        category_channel_1.add(another_user)
        SiteSetting.emoji_deny_list = "fu"
        current_user.user_option.update!(chat_quick_reactions_custom: "tada|smiley")

        Chat::MessageReactor.new(other_user, category_channel_1).react!(
          message_id: message_1.id,
          react_action: :add,
          emoji: "woman_detective",
        )
        Chat::MessageReactor.new(current_user, category_channel_1).react!(
          message_id: message_2.id,
          react_action: :add,
          emoji: "woman_detective",
        )
        Chat::MessageReactor.new(another_user, category_channel_1).react!(
          message_id: message_2.id,
          react_action: :add,
          emoji: "woman_detective",
        )
        Chat::MessageReactor.new(current_user, category_channel_1).react!(
          message_id: message_3.id,
          react_action: :add,
          emoji: "woman_detective",
        )
        Chat::MessageReactor.new(other_user, category_channel_1).react!(
          message_id: message_4.id,
          react_action: :add,
          emoji: "heart",
        )
      end

      it "adds, increments, decrements, removes, filters denied emojis, tracks frequently used, and ignores duplicate events" do
        sign_in(current_user)
        chat.visit_channel(category_channel_1)

        channel.click_quick_reaction(message_5, "tada")
        expect(channel).to have_reaction(message_5, "tada")
        page.driver.settled
        channel.open_emoji_picker(message_5)
        expect(page).to have_selector(
          '.emoji-picker .emoji-picker__section[data-section="favorites"] [data-emoji="tada"]',
        )
        find("body").send_keys(:escape)
        expect(page).to have_no_css(".emoji-picker")

        channel.hover_message(message_1)
        find('.chat-message-actions [data-emoji-name="+1"]').click
        expect(channel).to have_reaction(message_1, "+1")
        page.driver.settled

        channel.hover_message(message_1)
        find(".chat-message-actions .react-btn").click
        within(".emoji-picker") do
          expect(page).to have_css('[data-emoji="grimacing"]')
          find('.emoji-picker__section-btn[data-section="people_&_body"]').click
          expect(page).to have_css(
            '.emoji-picker__section[data-section="people_&_body"] img.emoji',
            minimum: 2,
          )
          expect(page).to have_no_css('[data-emoji="fu"]')
          expect(page).to have_no_css('[data-emoji="middle_finger"]')
          find('.emoji-picker__section-btn[data-section="smileys_&_emotion"]').click
          find('[data-emoji="nerd_face"]').click
        end
        expect(channel).to have_reaction(message_1, "nerd_face")
        page.driver.settled

        channel.react_to_message(message_1)
        find('.emoji-picker [data-emoji="grimacing"]').click
        expect(channel).to have_reaction(message_1, "grimacing")
        page.driver.settled

        expect(channel).to have_reaction(message_3, "woman_detective", 1)
        channel.click_reaction(message_3, "woman_detective")
        expect(channel).to have_no_reactions(message_3)
        page.driver.settled

        expect(channel).to have_reaction(message_2, "woman_detective", "2")
        channel.click_reaction(message_2, "woman_detective")
        expect(channel).to have_reaction(message_2, "woman_detective", "1")
        page.driver.settled

        expect(channel).to have_reaction(message_1, "woman_detective", 1)
        channel.click_reaction(message_1, "woman_detective")
        expect(channel).to have_reaction(message_1, "woman_detective", 2)
        page.driver.settled

        Chat::Publisher.publish_reaction!(category_channel_1, message_4, "add", other_user, "heart")
        channel.send_message("test") # cheap trick to ensure reaction has been processed
        expect(channel).to have_reaction(message_4, "heart", "1")
      end
    end

    context "when current user has multiple sessions" do
      before do
        Chat::MessageReactor.new(other_user, category_channel_1).react!(
          message_id: message_1.id,
          react_action: :add,
          emoji: "woman_detective",
        )
      end

      it "adds reaction on each session" do
        sign_in(current_user)
        chat.visit_channel(category_channel_1)

        using_session(:tab_1) do
          sign_in(current_user)
          chat.visit_channel(category_channel_1)

          channel.react_to_message(message_1)
          find('.emoji-picker [data-emoji="grimacing"]').click

          expect(channel).to have_reaction(message_1, "grimacing")
        end

        try_until_success(reason: "relies on MessageBus updates") do
          expect(channel).to have_reaction(message_1, "grimacing")
        end
      end
    end
  end

  context "when emojis are disabled" do
    before do
      SiteSetting.enable_emoji = false
      Chat::MessageReactor.new(other_user, category_channel_1).react!(
        message_id: message_1.id,
        react_action: :add,
        emoji: "woman_detective",
      )
    end

    it "hides existing reactions and the ways to add one" do
      sign_in(current_user)
      chat.visit_channel(category_channel_1)

      expect(channel).to have_no_reactions(message_1)

      message = channel.hover_message(message_1)
      expect(message).to have_css(".chat-message-actions")
      expect(message).to have_no_css(".chat-message-actions .react-btn")
      expect(message).to have_no_css(".chat-message-actions .chat-message-reaction")
    end
  end

  context "when mobile", mobile: true do
    fab!(:message_2) { Fabricate(:chat_message, chat_channel: category_channel_1) }

    before do
      Chat::MessageReactor.new(other_user, category_channel_1).react!(
        message_id: message_1.id,
        react_action: :add,
        emoji: "woman_detective",
      )
      Chat::MessageReactor.new(current_user, category_channel_1).react!(
        message_id: message_2.id,
        react_action: :add,
        emoji: "woman_detective",
      )
    end

    it "increments, removes, and adds favorite reactions" do
      sign_in(current_user)
      chat.visit_channel(category_channel_1)

      expect(channel).to have_reaction(message_1, "woman_detective", 1)
      channel.click_reaction(message_1, "woman_detective")
      expect(channel).to have_reaction(message_1, "woman_detective", 2)

      channel.emoji(message_1, "+1")
      expect(channel.message_reactions_list(message_1)).to have_css('[data-emoji-name="+1"]')

      expect(channel).to have_reaction(message_2, "woman_detective", 1)
      channel.click_reaction(message_2, "woman_detective")
      expect(channel).to have_no_reactions(message_2)
    end
  end
end
