# frozen_string_literal: true

describe "Discourse Livestream - Topic Livestream - Desktop - Authenticated" do
  fab!(:current_user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:category)
  let(:topic_page) { PageObjects::Pages::Topic.new }
  let(:composer) { PageObjects::Components::Composer.new }
  let(:topic_livestream) { PageObjects::Pages::TopicLivestream.new }

  before do
    SiteSetting.discourse_events_enabled = true
    SiteSetting.chat_enabled = true
    SiteSetting.discourse_post_event_enabled = true
    SiteSetting.discourse_post_event_allowed_on_groups = Group::AUTO_GROUPS[:everyone].to_s
    topic_livestream.stub_livestream_onebox
    sign_in(current_user)
  end

  def livestream_event_raw(location)
    <<~MD
      [event start="#{1.day.from_now.strftime("%Y-%m-%d")} 13:37" status="public" livestream="true" location="#{location}"]
      [/event]
    MD
  end

  context "when in a topic view" do
    it "creates a chat channel for livestream topics" do
      topic_livestream.create_livestream_event_topic(composer, topic_page)

      expect(topic_page).to have_css("#custom-chat-container")
      expect(topic_page).to have_css("#custom-chat-container .chat-channel-preview-card")
      expect(topic_page).to have_text(I18n.t("js.discourse_events.livestream.chat.rsvp_to_event"))
    end

    it "prompts users who disabled chat to enable it and then shows the chat" do
      current_user.user_option.update!(chat_enabled: false)

      topic_livestream.create_livestream_event_topic(composer, topic_page)

      expect(page).to have_css("body.livestream-chat-disabled-in-preferences")
      expect(page).to have_css("#custom-chat-container.livestream-chat-disabled")
      expect(page).to have_no_css("body.chat-enabled")
      expect(page).to have_no_css(".chat-header-icon")

      find("#custom-chat-container.livestream-chat-disabled .empty-state__cta button").click

      expect(page).to have_css("body.chat-enabled")
      expect(page).to have_no_css("body.livestream-chat-disabled-in-preferences")
      expect(page).to have_no_css("#custom-chat-container.livestream-chat-disabled")
      expect(topic_page).to have_css("#custom-chat-container .chat-channel-preview-card")
      expect(page).to have_no_css(".chat-header-icon")
      expect(current_user.user_option.reload.chat_enabled).to eq(true)
    end

    it "does not create a chat channel for regular topics" do
      topic_livestream.create_regular_topic(composer, topic_page)

      expect(topic_page).not_to have_css("#custom-chat-container")
      expect(topic_page).not_to have_text(
        I18n.t("js.discourse_events.livestream.chat.rsvp_to_event"),
      )
    end

    it "restores a missing livestream embed in an open topic without a reload" do
      Jobs.run_later!
      post =
        PostCreator.create!(
          current_user,
          title: "Creating a livestream event topic",
          raw: livestream_event_raw(PageObjects::Pages::TopicLivestream::LIVESTREAM_URL),
          category: category.id,
        )
      topic_page.visit_topic(post.topic)

      expect(topic_page).to have_css(".event-livestream")
      expect(topic_page).to have_no_css(".event-livestream .livestream-player")

      Jobs::WarmLivestreamOnebox.new.execute(
        event_id: post.id,
        url: PageObjects::Pages::TopicLivestream::LIVESTREAM_URL,
      )

      expect(topic_page).to have_css(".event-livestream .livestream-player")
    end
  end
end
