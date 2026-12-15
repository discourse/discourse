# frozen_string_literal: true

RSpec.describe TopicsController do
  fab!(:admin)

  before do
    SiteSetting.discourse_events_enabled = true
    SiteSetting.discourse_post_event_enabled = true
  end

  describe "#merge_topic" do
    it "protects registration submissions when an older event would become the destination's first post" do
      source = Fabricate(:post, user: admin, created_at: 1.day.ago)
      event = Fabricate(:event, post: source)
      registration = Fabricate(:event_registration, event:)
      destination = Fabricate(:post)
      sign_in(admin)

      post "/t/#{source.topic_id}/merge-topic.json",
           params: {
             destination_topic_id: destination.topic_id,
             chronological_order: "true",
           }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body.fetch("errors")).to contain_exactly(
        I18n.t("discourse_post_event.errors.models.event.cannot_move_with_registrations"),
      )
      expect(destination.topic.reload.first_post).to eq(destination)
      export =
        DiscourseEvents::Events::RegistrationExport.new(source.topic.reload.first_post.event, admin)
      expect(export.each_row.to_a.sole).to include(
        registration.username,
        registration.answers.fetch("notes"),
      )
    end
  end

  describe "#move_posts" do
    it "prevents splitting off an event with withdrawn submissions while allowing its replies to move" do
      event = create_post_with_event(admin, 'status="public"').event
      Fabricate(:event_registration, event:, withdrawn_at: Time.current)
      reply = Fabricate(:post, topic: event.post.topic)
      sign_in(admin)
      url = "/t/#{event.post.topic_id}/move-posts.json"

      expect {
        post url, params: { post_ids: [event.post.id, reply.id], title: "Moved event and replies" }
      }.not_to change(Topic, :count)
      expect(response).to have_http_status(:unprocessable_entity)

      post url, params: { post_ids: [reply.id], title: "Separate discussion of the event" }
      expect(response).to have_http_status(:ok)
      expect(reply.reload.topic_id).not_to eq(event.post.topic_id)
    end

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

    context "with a registration report for an event in a personal message" do
      fab!(:cohost, :user)
      fab!(:source_pm) { Fabricate(:private_message_topic, user: admin, recipient: cohost) }
      fab!(:event) { Fabricate(:event, post: Fabricate(:post, topic: source_pm, user: admin)) }
      let(:report_url) { "/t/#{event.reload.registration_topic_id}.json" }

      before do
        event.update!(host_user_ids: [cohost.id])
        Fabricate(:event_registration, event:)
        Jobs::ReportEventRegistrations.new.execute(event_id: event.id)
        sign_in(cohost)
      end

      it "revokes and restores report access with the cohost's source PM membership" do
        get report_url
        expect(response).to have_http_status(:ok)

        SiteSetting.discourse_events_enabled = false
        source_pm.remove_allowed_user(admin, cohost)
        get report_url
        expect(response).to have_http_status(:not_found)

        source_pm.invite(admin, cohost.username)
        get report_url
        expect(response).to have_http_status(:ok)
      end

      it "keeps report access through an allowed group until that group is removed" do
        group = Fabricate(:group)
        group.add(cohost)
        source_pm.invite_group(admin, group)
        expect(source_pm.allowed_users.reload).not_to include(cohost)
        get report_url
        expect(response).to have_http_status(:ok)

        source_pm.remove_allowed_group(admin, group.name)
        get report_url
        expect(response).to have_http_status(:not_found)

        source_pm.invite_group(admin, group)
        get report_url
        expect(response).to have_http_status(:ok)
      end
    end
  end
end
