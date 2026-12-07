# frozen_string_literal: true

RSpec.describe TopicsController do
  fab!(:admin)

  before do
    SiteSetting.discourse_events_enabled = true
    SiteSetting.discourse_post_event_enabled = true
  end

  describe "#move_posts" do
    it "keeps replies in the registration report when staff move or split posts" do
      event = Fabricate(:event)
      registration = Fabricate(:event_registration, event:)
      Jobs::ReportEventRegistrations.new.execute(event_id: event.id)
      reply = Post.find(registration.reload.report_post_id)
      report = reply.topic
      destination = Fabricate(:private_message_topic)
      sign_in(admin)
      SiteSetting.discourse_events_enabled = false

      get "/t/#{destination.id}.json"
      expect(response.parsed_body.fetch("details")).to include(
        "can_move_posts" => true,
        "can_split_merge_topic" => true,
      )
      get "/t/#{report.id}.json"
      expect(response.parsed_body.fetch("details")).not_to include(
        "can_move_posts",
        "can_split_merge_topic",
      )

      post "/t/#{report.id}/move-posts.json",
           params: {
             post_ids: [reply.id],
             destination_topic_id: destination.id,
           }
      expect(response).to have_http_status(:forbidden)
      expect {
        post "/t/#{report.id}/move-posts.json",
             params: {
               post_ids: [reply.id],
               title: "New discussion",
             }
      }.not_to change(Topic, :count)
      expect(response).to have_http_status(:forbidden)
      expect(reply.reload.topic_id).to eq(report.id)
    end
  end

  describe "#show" do
    let(:post) { PostCreator.create!(admin, title: "Community hangout", raw: <<~RAW) }
        [event start="2026-10-22T13:00:00.000Z" end="2026-10-22T14:00:00.000Z" timezone="America/New_York" location="Town hall"]
        Meet **the community**
        [/event]
      RAW

    it "does not publish event schema when post events are disabled" do
      topic = post.topic
      SiteSetting.discourse_post_event_enabled = false

      get topic.url

      expect(response.status).to eq(200)
      expect(response.body).not_to include('"@type":"Event"')
    end

    it "publishes event schema for ordinary and crawler HTML requests" do
      [nil, "Googlebot"].each do |user_agent|
        headers = user_agent ? { "HTTP_USER_AGENT" => user_agent } : {}
        get post.topic.url, headers: headers

        expect(response.status).to eq(200)
        script =
          Nokogiri
            .HTML5(response.body)
            .css('script[type="application/ld+json"]')
            .find { |element| element.text.include?('"@type":"Event"') }
        expect(script).to be_present, "missing Event schema for #{user_agent || "ordinary request"}"
        schema = JSON.parse(script.text)
        expect(schema).to include(
          "@context" => "https://schema.org",
          "@type" => "Event",
          "name" => "Community hangout",
          "description" => "Meet the community",
          "startDate" => "2026-10-22T09:00:00.000-04:00",
          "endDate" => "2026-10-22T10:00:00.000-04:00",
        )
      end
    end
  end
end
