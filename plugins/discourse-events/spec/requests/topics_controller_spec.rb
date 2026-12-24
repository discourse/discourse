# frozen_string_literal: true

RSpec.describe TopicsController do
  describe "#show" do
    context "with an event in the first post" do
      fab!(:admin)

      before do
        SiteSetting.discourse_events_enabled = true
        SiteSetting.discourse_post_event_enabled = true
      end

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
          expect(script).to be_present,
          "missing Event schema for #{user_agent || "ordinary request"}"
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

    # The full-page mobile Zoom view is a client-side route rendered by the topic
    # controller, so the server just needs to serve the topic at that path.
    describe "the full-page Zoom route" do
      fab!(:current_user, :user)
      fab!(:tag) { Fabricate(:tag, name: "livestream") }
      fab!(:topic) { Fabricate(:topic, user: current_user, tags: [tag]) }
      fab!(:post) { Fabricate(:post, user: current_user, topic: topic, post_number: 1) }
      fab!(:event) do
        Fabricate(
          :event,
          post: post,
          location: "https://us06web.zoom.us/j/123456789?pwd=secret",
          livestream: true,
          original_starts_at: 5.minutes.ago.iso8601,
          original_ends_at: 1.hour.from_now.iso8601,
        )
      end

      before do
        SiteSetting.discourse_events_enabled = true
        SiteSetting.discourse_post_event_enabled = true
        SiteSetting.livestream_zoom_enabled = true
        SiteSetting.livestream_zoom_sdk_key = "sdk-key"
        SiteSetting.livestream_zoom_sdk_secret = "sdk-secret"
      end

      it "serves the topic" do
        get "/t/#{topic.slug}/#{topic.id}/zoom"

        expect(response.status).to eq(200)
      end

      it "returns not found for an unknown topic" do
        get "/t/#{topic.slug}/-1/zoom"

        expect(response.status).to eq(404)
      end
    end
  end
end
