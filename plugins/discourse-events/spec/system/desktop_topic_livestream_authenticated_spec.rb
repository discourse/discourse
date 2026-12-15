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
    topic_livestream.cache_livestream_onebox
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

    it "does not create a chat channel for regular topics" do
      topic_livestream.create_regular_topic(composer, topic_page)

      expect(topic_page).not_to have_css("#custom-chat-container")
      expect(topic_page).not_to have_text(
        I18n.t("js.discourse_events.livestream.chat.rsvp_to_event"),
      )
    end

    it "shows the new embed without a reload when the livestream link changes" do
      new_url = "https://www.youtube.com/live/def456"
      Discourse.cache.write(
        Oneboxer.onebox_cache_key(new_url),
        { onebox: "<aside class='new-livestream'>new livestream</aside>" },
      )
      Jobs.run_immediately!
      post =
        PostCreator.create!(
          current_user,
          title: "Creating a livestream event topic",
          raw: livestream_event_raw(PageObjects::Pages::TopicLivestream::LIVESTREAM_URL),
          category: category.id,
        )
      topic_page.visit_topic(post.topic)

      expect(topic_page).to have_css(".event-livestream", text: "cached livestream")

      Jobs.run_later!
      PostRevisor.new(post).revise!(current_user, raw: livestream_event_raw(new_url))

      expect(topic_page).to have_no_css(".event-livestream", text: "cached livestream")

      Jobs::WarmLivestreamOnebox.new.execute(event_id: post.id, url: new_url)

      expect(topic_page).to have_css(".event-livestream .new-livestream")
    end
  end
end
