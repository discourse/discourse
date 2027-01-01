# frozen_string_literal: true

RSpec.describe "Event access control" do
  fab!(:admin) { Fabricate(:admin, refresh_auto_groups: true) }
  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }

  before do
    SiteSetting.discourse_events_enabled = true
    SiteSetting.discourse_post_event_enabled = true
  end

  describe "editing a post whose author is not allowed to create events" do
    fab!(:topic) { Fabricate(:topic, user:) }
    fab!(:first_post) { Fabricate(:post, user:, topic:) }

    let(:event_raw) { "[event start=\"2030-04-24 14:15\" status=\"public\"]\n[/event]" }

    it "does not recreate a deleted event when the raw is unchanged" do
      first_post.revise(admin, raw: event_raw)
      first_post.reload.event.destroy!
      sign_in(user)

      put "/posts/#{first_post.id}.json",
          params: {
            post: {
              raw: event_raw,
              edit_reason: "Clarify notes",
            },
          }

      expect(response.status).to eq(200)
      expect(first_post.reload.event).to be_nil
    end

    it "does not create an event when the system user rewrites the raw" do
      first_post.revise(Discourse.system_user, { raw: event_raw }, skip_validations: true)

      expect(first_post.reload.raw).to eq(event_raw)
      expect(first_post.event).to be_nil
    end

    it "does not create an event when staff change only the title" do
      first_post.revise(Discourse.system_user, { raw: event_raw }, skip_validations: true)
      sign_in(admin)

      put "/t/#{topic.slug}/#{topic.id}.json", params: { title: "A clearer title for this topic" }

      expect(response.status).to eq(200)
      expect(first_post.reload.event).to be_nil
    end
  end

  it "keeps syncing events when the system user rewrites the raw of an allowed author" do
    event_post = create_post_with_event(admin)

    event_post.revise(
      Discourse.system_user,
      { raw: "[event start=\"2030-04-24 14:15\" status=\"public\"]\n[/event]" },
      skip_validations: true,
    )

    expect(event_post.reload.event.original_starts_at).to eq_time(Time.utc(2030, 4, 24, 14, 15))
  end

  it "creates the livestream chat channel when staff publish a private message after its author can no longer edit it" do
    SiteSetting.chat_enabled = true
    SiteSetting.discourse_post_event_allowed_on_groups = Fabricate(:group, users: [user]).id.to_s
    event_post =
      PostCreator.create!(
        user,
        title: "Planning the community livestream",
        raw:
          "[event start=\"2030-04-24 14:15\" status=\"public\" livestream=\"true\" location=\"https://www.youtube.com/watch?v=dQw4w9WgXcQ\"]\n[/event]",
        archetype: Archetype.private_message,
        target_usernames: admin.username,
      )
    freeze_time((SiteSetting.post_edit_time_limit + 1).minutes.from_now)
    sign_in(admin)

    put "/t/#{event_post.topic_id}/convert-topic/public.json",
        params: {
          category_id: Fabricate(:category).id,
        }

    expect(response.status).to eq(200)
    expect(
      DiscourseEvents::Livestream::TopicChatChannel.exists?(topic_id: event_post.topic_id),
    ).to eq(true)
  end

  describe "events on posts the user cannot see" do
    fab!(:private_message_post) { Fabricate(:private_message_post, user: admin) }
    fab!(:event) { Fabricate(:event, post: private_message_post) }
    fab!(:invitee) { Fabricate(:post_event_invitee, event:, user: admin) }

    let(:event_path) { "/discourse-post-event/events/#{event.id}" }

    before { sign_in(user) }

    it "returns 404 from every event endpoint" do
      requests = {
        "show" => -> { get "#{event_path}.json" },
        "destroy" => -> { delete "#{event_path}.json" },
        "invite" => -> { post "#{event_path}/invite.json" },
        "bulk invite" => -> { post "#{event_path}/bulk-invite.json" },
        "CSV bulk invite" => -> { post "#{event_path}/csv-bulk-invite.json" },
        "invitees index" => -> { get "#{event_path}/invitees.json" },
        "invitees create" => -> do
          post "#{event_path}/invitees.json", params: { invitee: { status: "going" } }
        end,
        "invitees update" => -> do
          put "#{event_path}/invitees/#{invitee.id}.json", params: { invitee: { status: "going" } }
        end,
        "invitees destroy" => -> { delete "#{event_path}/invitees/#{invitee.id}.json" },
        "CSV export" => -> do
          post "/export_csv/export_entity.json",
               params: {
                 entity: "post_event",
                 args: {
                   id: event.id,
                 },
               }
        end,
      }

      statuses =
        requests.transform_values do |request|
          request.call
          response.status
        end

      expect(statuses).to eq(requests.transform_values { 404 })
    end

    it "returns 404 for invitees when the query string names a visible event" do
      visible_event = Fabricate(:event)

      get "#{event_path}/invitees.json", params: { event_id: visible_event.id }

      expect(response.status).to eq(404)
    end
  end
end
