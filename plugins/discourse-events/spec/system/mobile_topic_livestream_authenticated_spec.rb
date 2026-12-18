# frozen_string_literal: true

describe "Discourse Livestream - Topic Livestream - Mobile - Authenticated", mobile: true do
  fab!(:admin)
  fab!(:current_user) { Fabricate(:user, trust_level: TrustLevel[3]) }
  fab!(:category)
  let(:topic_page) { PageObjects::Pages::Topic.new }
  let(:composer) { PageObjects::Components::Composer.new }
  let(:topic_livestream) { PageObjects::Pages::TopicLivestream.new }

  before do
    SiteSetting.discourse_events_enabled = true
    SiteSetting.chat_enabled = true
    SiteSetting.discourse_post_event_enabled = true
    topic_livestream.stub_livestream_onebox
    sign_in(admin)
  end

  context "when in a topic view" do
    it "does not display livestream chat icon on regular topics" do
      topic_livestream.create_regular_topic(composer, topic_page)
      expect(topic_page).not_to have_css(".livestream-header-icon")
    end

    it "shows the livestream icon and opens a chat preview when tapped" do
      topic_livestream.create_livestream_event_topic(composer, topic_page)

      expect(topic_page).to have_css(".chat-header-icon")

      expect(topic_page).to have_css(".livestream-header-icon")

      find(".livestream-header-icon").click
      expect(topic_page).to have_css("#custom-chat-container")
      expect(topic_page).to have_css(".chat-channel-preview-card")
    end

    context "when the user has disabled chat in their preferences" do
      let(:prompt) { "#custom-chat-container.livestream-chat-disabled" }

      before { admin.user_option.update!(chat_enabled: false) }

      it "shows a closable prompt that enables chat" do
        topic_livestream.create_livestream_event_topic(composer, topic_page)

        expect(page).to have_css(".search-dropdown + .livestream-header-icon")

        find(".livestream-header-icon").click
        expect(page).to have_css(prompt)

        find("#{prompt} .livestream-chat-close button").click
        expect(page).to have_no_css(".livestream-chat-modal")

        find(".livestream-header-icon").click
        find("#{prompt} .empty-state__cta button").click

        expect(page).to have_css(".livestream-chat-modal .chat-channel-preview-card")
        expect(admin.user_option.reload.chat_enabled).to eq(true)
      end

      it "shows a closable prompt in the drawer when modal chat is off" do
        SiteSetting.livestream_enable_modal_chat_on_mobile = false
        topic_livestream.create_livestream_event_topic(composer, topic_page)

        find(".livestream-header-icon").click
        find("#{prompt}.mobile .livestream-chat-close button").click
        expect(page).to have_no_css("#{prompt}.mobile")

        find(".livestream-header-icon").click
        find("#{prompt} .empty-state__cta button").click
        expect(page).to have_css("#custom-chat-container .chat-channel-preview-card")
      end
    end

    context "when the user is going to the event" do
      it "opens the chat channel and allows chatting after clicking the header icon" do
        topic_livestream.create_livestream_event_topic(composer, topic_page)

        find(".going-button").click
        find(".livestream-header-icon").click
        expect(topic_page).to have_css("#custom-chat-container")
        expect(topic_page).to have_css(".chat-drawer")

        expect(topic_page).to have_css(".chat-composer")
      end
    end
  end
end
