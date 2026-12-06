# frozen_string_literal: true

RSpec.describe DiscourseEvents::OccurrenceParticipantsController do
  fab!(:event) { Fabricate(:event, recurrence: "every_week") }
  fab!(:regular, :user)
  fab!(:occasionally, :user)

  before do
    SiteSetting.discourse_events_enabled = true
    SiteSetting.discourse_post_event_enabled = true
  end

  describe "#index" do
    it "pages through the selected date and status" do
      event.create_invitees(
        [
          {
            user_id: regular.id,
            status: DiscourseEvents::Events::Invitee.statuses[:going],
            recurring: true,
          },
          {
            user_id: occasionally.id,
            status: DiscourseEvents::Events::Invitee.statuses[:going],
            recurring: false,
          },
        ],
      )

      stub_const(described_class, :PAGE_SIZE, 1) do
        path = "/discourse-post-event/events/#{event.id}/occurrences/participants.json"
        get path, params: { starts_at: event.starts_at.iso8601, status: "going" }
        expect(response.status).to eq(200)
        expect(response.parsed_body["users"].pluck("id")).to eq([regular.id])

        get path,
            params: {
              starts_at: event.starts_at.iso8601,
              status: "going",
              after_user_id: response.parsed_body["next_user_id"],
            }
        expect(response.parsed_body["users"].pluck("id")).to eq([occasionally.id])
        expect(response.parsed_body["next_user_id"]).to be_nil

        get path, params: { starts_at: (event.starts_at + 1.week).iso8601, status: "going" }
        expect(response.parsed_body["users"].pluck("id")).to eq([regular.id])

        get path, params: { starts_at: event.starts_at.iso8601, status: "interested" }
        expect(response.parsed_body["users"]).to be_empty
      end
    end

    it "preserves the effective RSVPs when a member leaves after the occurrence" do
      first = event.starts_at
      event.update!(original_ends_at: first + 1.hour)
      regular_invitee =
        DiscourseEvents::Events::Invitee.create_attendance!(
          regular.id,
          event.id,
          :going,
          recurring: true,
        )
      DiscourseEvents::Events::Invitee.create_attendance!(
        occasionally.id,
        event.id,
        :going,
        recurring: true,
      )
      monitor = Jobs::DiscourseCalendar::MonitorEventDates.new
      freeze_time(first + 2.hours)
      monitor.execute({})

      second = event.reload.starts_at
      path = "/discourse-post-event/events/#{event.id}/occurrences"
      sign_in(occasionally)
      put "#{path}.json", params: { starts_at: second.iso8601, status: "not_going" }
      expect(response.status).to eq(200)
      freeze_time(second + 2.hours)
      monitor.execute({})
      monitor.execute({})

      sign_in(regular)
      delete "/discourse-post-event/events/#{event.id}/invitees/#{regular_invitee.id}.json"
      expect(response.status).to eq(200)
      expect(DiscourseEvents::Events::Invitee.exists?(regular_invitee.id)).to eq(false)

      get "#{path}.json", params: { starts_at: second.iso8601 }
      expect(response.parsed_body["occurrences"].sole).to include(
        "ended" => true,
        "going" => 1,
        "status" => "going",
      )
      get "#{path}/participants.json", params: { starts_at: second.iso8601, status: "going" }
      expect(response.parsed_body["users"].pluck("id")).to eq([regular.id])
      get "#{path}/participants.json", params: { starts_at: second.iso8601, status: "not_going" }
      expect(response.parsed_body["users"].pluck("id")).to eq([occasionally.id])
    end

    it "does not infer a roster for a last occurrence finished before history was recorded" do
      Fabricate(
        :post_event_invitee,
        event:,
        recurring: true,
        status: DiscourseEvents::Events::Invitee.statuses[:going],
      )
      date = event.current_event_date
      freeze_time(date.starts_at + 2.days)
      date.update!(finished_at: Time.current)
      path = "/discourse-post-event/events/#{event.id}/occurrences"
      get "#{path}.json", params: { starts_at: date.starts_at.iso8601 }
      expect(response.parsed_body["occurrences"].first).to include("ended" => true)
      expect(response.parsed_body["occurrences"].first).not_to have_key("going")
      get "#{path}/participants.json",
          params: {
            starts_at: date.starts_at.iso8601,
            status: "going",
          }
      expect(response.parsed_body["users"]).to be_empty
    end

    it "requires permission to see the event participants" do
      private_event = Fabricate(:private_event, recurrence: "every_week")
      get "/discourse-post-event/events/#{private_event.id}/occurrences/participants.json",
          params: {
            starts_at: private_event.starts_at.iso8601,
            status: "going",
          }
      expect(response.status).to eq(403)
    end
  end
end
