# frozen_string_literal: true

RSpec.describe DiscourseEvents::OccurrencesController do
  fab!(:user)
  fab!(:event) { Fabricate(:event, recurrence: "every_week") }
  let(:path) { "/discourse-post-event/events/#{event.id}/occurrences.json" }

  before do
    SiteSetting.discourse_events_enabled = true
    SiteSetting.discourse_post_event_enabled = true
    sign_in(user)
  end

  describe "#index" do
    it "does not substitute the current date for a link after a schedule change" do
      old_start = event.starts_at + 1.week
      event.update!(original_starts_at: event.original_starts_at + 1.hour)
      get path, params: { starts_at: old_start.iso8601(3) }
      expect(response.status).to eq(404)

      get path
      expect(response.parsed_body.fetch("occurrences").first.fetch("starts_at")).to eq(
        event.reload.starts_at.utc.iso8601(3),
      )
    end

    it "keeps the shared link, individual answers and capacity after a time change" do
      start = 1.day.from_now.utc.change(hour: 18)
      event.update!(original_starts_at: start, timezone: "UTC", max_attendees: 1)
      DiscourseEvents::Events::Invitee.create_attendance!(
        user.id,
        event.id,
        :going,
        recurring: true,
      )
      get path
      meeting = response.parsed_body.fetch("occurrences").second
      link = { occurrence_key: meeting.fetch("occurrence_key") }
      put path, params: { starts_at: meeting.fetch("starts_at"), status: "not_going" }
      expect(response.status).to eq(200)

      attendee = Fabricate(:user)
      sign_in(attendee)
      put path, params: { starts_at: meeting.fetch("starts_at"), status: "going" }
      expect(response.status).to eq(200)

      event.update!(original_starts_at: start + 1.hour)
      get path, params: link
      expect(response.parsed_body.fetch("occurrences").first).to include(
        "starts_at" => (start + 1.week + 1.hour).iso8601(3),
        "status" => "going",
        "going" => 1,
        "at_capacity" => true,
      )

      sign_in(user)
      get path, params: link
      expect(response.parsed_body.fetch("occurrences").first.fetch("status")).to eq("not_going")
    end

    it "keeps surviving meetings and retires links and RSVPs for removed dates" do
      get path
      kept, removed = response.parsed_body.fetch("occurrences").values_at(1, 2)
      put path, params: { starts_at: removed.fetch("starts_at"), status: "going" }
      expect(response.status).to eq(200)

      event.update!(recurrence_until: event.starts_at + 10.days)
      get path, params: { occurrence_key: kept.fetch("occurrence_key") }
      expect(response.parsed_body.fetch("occurrences").first.fetch("starts_at")).to eq(
        kept.fetch("starts_at"),
      )

      event.update!(recurrence_until: nil)
      get path, params: { occurrence_key: removed.fetch("occurrence_key") }
      expect(response.status).to eq(404)

      get path
      replacement = response.parsed_body.fetch("occurrences").third
      expect(replacement).to include("starts_at" => removed.fetch("starts_at"), "going" => 0)
      expect(replacement.fetch("occurrence_key")).not_to eq(removed.fetch("occurrence_key"))
    end

    it "retires occurrence links and calendar UIDs when the event is recreated on its post" do
      post = event.post
      start = event.original_starts_at
      feed = "/discourse-post-event/events.ics"
      window = {
        post_id: post.id,
        after: (start - 1.hour).iso8601,
        before: (start + 1.hour).iso8601,
      }
      keys = []
      uids = []

      3.times do |generation|
        get path
        meeting = response.parsed_body.fetch("occurrences").first
        expect(meeting.fetch("going")).to eq(0)
        key = meeting.fetch("occurrence_key")
        expect(keys).not_to include(key)
        keys << key
        get feed, params: window
        uid = response.body.lines.find { |line| line.start_with?("UID:") }
        expect(uid).to be_present
        expect(uids).not_to include(uid)
        uids << uid
        get path, params: { starts_at: meeting.fetch("starts_at") }
        expect(response.status).to eq(generation.zero? ? 200 : 404)
        put path, params: { occurrence_key: key, status: "going" }
        expect(response.status).to eq(200)

        keys
          .excluding(key)
          .each do |retired|
            get path, params: { occurrence_key: retired }
            expect(response.status).to eq(404)
            put path, params: { occurrence_key: retired, status: "not_going" }
            expect(response.status).to eq(400)
          end
        break if generation == 2

        user.update!(suspended_till: 1.day.from_now)
        post.reload.event.destroy!
        user.update!(suspended_till: nil)
        Fabricate(:event, post:, recurrence: "every_week", original_starts_at: start)
      end
    end

    it "counts all reservations and limits the avatar sample on each date" do
      SiteSetting.displayed_invitees_limit = 25
      event.update!(max_attendees: 1000)
      7.times do
        Fabricate(
          :post_event_invitee,
          event:,
          status: DiscourseEvents::Events::Invitee.statuses[:going],
          recurring: true,
        )
      end

      get path
      expect(response.status).to eq(200)
      dates = response.parsed_body.fetch("occurrences")
      expect(dates.pluck("going").uniq).to eq([7])
      expect(dates.map { |date| date.fetch("sample_users").size }.uniq).to eq([5])
    end

    it "keeps attendance private for a visible topic with a hidden invited group" do
      group =
        Fabricate(
          :group,
          visibility_level: Group.visibility_levels[:owners],
          members_visibility_level: Group.visibility_levels[:owners],
        )
      event.update!(
        status: DiscourseEvents::Events::Event.statuses[:private],
        raw_invitees: [group.name],
      )
      get path
      expect(response.status).to eq(200)
      date = response.parsed_body.fetch("occurrences").first
      expect(date).to include("status" => nil)
      expect(date.keys).not_to include("sample_users", "going")
      put path, params: { starts_at: date.fetch("starts_at"), status: "going" }
      expect(response.status).to eq(403)
    end
  end

  describe "#update" do
    it "keeps an ended date read-only on either side of the series rollover" do
      start = event.starts_at
      finish = start + 90.minutes
      event.update!(original_ends_at: finish)
      key = event.occurrence_key(start)
      freeze_time(finish)

      get path, params: { occurrence_key: key }
      expect(response.parsed_body["occurrences"].first).to include(
        "starts_at" => start.iso8601(3),
        "ended" => true,
        "current" => true,
      )
      expect(response.parsed_body["occurrences"].first).not_to have_key("going")
      expect(response.parsed_body["occurrences"].second).to include("ended" => false)
      put path, params: { starts_at: start.iso8601(3), status: "going" }
      expect(response.status).to eq(403)
      post "/discourse-post-event/events/#{event.id}/invitees.json",
           params: {
             invitee: {
               status: "going",
             },
           }
      expect(response.status).to eq(403)

      future = start + 1.week
      put path, params: { starts_at: future.iso8601(3), status: "going" }
      expect(response.status).to eq(200)
      event.set_next_recurrent_event_date
      get path, params: { occurrence_key: key }
      expect(response.parsed_body["occurrences"].sole).to include(
        "starts_at" => start.iso8601(3),
        "ends_at" => finish.iso8601(3),
        "ended" => true,
        "current" => false,
      )
      put path, params: { starts_at: start.iso8601(3), status: "going" }
      expect(response.status).to eq(400)
    end

    it "resolves the displayed milliseconds to the stored current occurrence" do
      start = event.starts_at.change(usec: 123_456)
      event.update!(original_starts_at: start)
      get path, params: { starts_at: start.iso8601(3) }
      date = response.parsed_body.fetch("occurrences").first
      expect(date).to include("current" => true)

      put path, params: { starts_at: date.fetch("starts_at"), status: "going" }
      expect(response.status).to eq(200)
      expect(response.parsed_body.fetch("occurrences").first).to include(
        "going" => 1,
        "status" => "going",
      )
      stored = DiscourseEvents::Events::OccurrenceResponse.find_by!(invitee: event.invitees.sole)
      expect(stored.starts_at.iso8601(6)).to eq(start.iso8601(6))

      put path, params: { starts_at: (start + 1.week).iso8601(3), status: "going" }
      expect(response.status).to eq(400)
    end

    it "applies a single exception to a recurring RSVP and removes it on request" do
      invitee =
        DiscourseEvents::Events::Invitee.create_attendance!(
          user.id,
          event.id,
          :going,
          recurring: true,
        )
      get path
      expect(response.status).to eq(200)
      dates = response.parsed_body.fetch("occurrences")
      expect(dates.length).to eq(6)
      expect(dates.first["current"]).to eq(true)
      second = dates.second.fetch("starts_at")
      put path, params: { starts_at: second, status: "interested" }
      expect(response.status).to eq(200)
      dates = response.parsed_body.fetch("occurrences")
      expect(dates.second).to include("going" => 0, "status" => "interested")
      expect(dates.third).to include("going" => 1, "status" => "going")
      expect(invitee.reload).to be_recurring

      freeze_time(event.original_starts_at + 1.hour)
      event.set_next_recurrent_event_date
      expect(invitee.reload.status).to eq(DiscourseEvents::Events::Invitee.statuses[:interested])
      expect(invitee).to be_recurring

      put path, params: { starts_at: second, status: nil }
      expect(response.status).to eq(200)
      expect(response.parsed_body["occurrences"].first).to include(
        "going" => 1,
        "status" => "going",
      )
      expect(invitee.reload).to be_going
    end

    it "applies the site capacity to each date and rejects dates outside the series" do
      SiteSetting.discourse_post_event_max_attendees_limit = 1
      first = event.starts_at
      second = first + 1.week
      put path, params: { starts_at: (second + 1.day).iso8601, status: "going" }
      expect(response.status).to eq(400)

      put path, params: { starts_at: second.iso8601, status: "going" }
      expect(response.status).to eq(200)
      expect(response.parsed_body["occurrences"].second).to include("at_capacity" => true)
      expect(response.parsed_body["occurrences"].first).to include("going" => 0)

      sign_in(Fabricate(:user))
      put path, params: { starts_at: second.iso8601, status: "going" }
      expect(response.status).to eq(422)
      post "/discourse-post-event/events/#{event.id}/invitees.json",
           params: {
             invitee: {
               status: "going",
               recurring: true,
             },
           }
      expect(response.status).to eq(422)
      put path, params: { starts_at: first.iso8601, status: "going" }
      expect(response.status).to eq(200)
    end
  end
end
