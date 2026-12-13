# frozen_string_literal: true

describe "discourse_post_event_recurrence" do
  let(:user_1) { Fabricate(:user, admin: true, refresh_auto_groups: true) }
  let(:topic_1) { Fabricate(:topic, user: user_1) }
  let(:post_1) { Fabricate(:post, topic: topic_1) }
  let(:starts_at) { Time.zone.parse("2020-09-10 19:00") }
  let(:post_event_1) do
    Fabricate(
      :event,
      post: post_1,
      original_starts_at: starts_at,
      original_ends_at: starts_at + 1.hour,
    )
  end

  before do
    freeze_time(starts_at + 1.minute)

    SiteSetting.discourse_events_enabled = true
    SiteSetting.discourse_post_event_enabled = true
  end

  it "delete previous notifications before creating a new one for invites" do
    going_user = Fabricate(:user)
    DiscourseEvents::Events::Invitee.create_attendance!(going_user.id, post_event_1.id, :going)

    post_event_1.update!(original_starts_at: starts_at + 10.minutes)
    post_event_1.set_next_recurrent_event_date
    post_event_1.update!(original_starts_at: starts_at - 10.minutes)
    post_event_1.set_next_recurrent_event_date

    expect(
      going_user
        .notifications
        .where(notification_type: Notification.types[:event_invitation])
        .count,
    ).to eq(1)
  end

  describe "every_month" do
    before { post_event_1.update!(recurrence: "every_month") }

    it "sets the next month at the same weekday" do
      post_event_1.set_next_recurrent_event_date

      expect(post_event_1.starts_at).to eq_time(Time.zone.parse("2020-10-08 19:00"))
    end
  end

  describe "every_week" do
    before { post_event_1.update!(recurrence: "every_week") }

    it "sets the next week at the same weekday" do
      post_event_1.set_next_recurrent_event_date

      expect(post_event_1.starts_at).to eq_time(Time.zone.parse("2020-09-17 19:00"))
    end
  end

  describe "every_two_weeks" do
    before { post_event_1.update!(recurrence: "every_two_weeks") }

    it "sets in two weeks at the same weekday" do
      post_event_1.set_next_recurrent_event_date

      expect(post_event_1.starts_at).to eq_time(Time.zone.parse("2020-09-24 19:00"))
    end
  end

  describe "every_four_weeks" do
    before { post_event_1.update!(recurrence: "every_four_weeks") }

    it "sets in four weeks at the same weekday" do
      post_event_1.set_next_recurrent_event_date

      expect(post_event_1.starts_at).to eq_time(Time.zone.parse("2020-10-08 19:00"))
    end
  end

  describe "every_day" do
    before { post_event_1.update!(recurrence: "every_day") }

    it "sets the next day" do
      post_event_1.set_next_recurrent_event_date

      expect(post_event_1.starts_at).to eq_time(Time.zone.parse("2020-09-11 19:00"))
    end
  end

  describe "every_weekday" do
    before do
      post_event_1.update!(
        original_starts_at: Time.zone.parse("2020-09-11 19:00"),
        original_ends_at: Time.zone.parse("2020-09-11 19:00") + 1.hour,
        recurrence: "every_weekday",
      )
    end

    it "sets the next day" do
      freeze_time(post_event_1.original_starts_at + 1.minute)
      post_event_1.set_next_recurrent_event_date

      expect(post_event_1.starts_at).to eq_time(Time.zone.parse("2020-09-14 19:00"))
    end
  end

  context "when the event has a timezone" do
    describe "every_month" do
      before { post_event_1.update!(recurrence: "every_month", timezone: "America/New_York") }

      it "sets the next month at the same weekday" do
        freeze_time(starts_at + 1.day)

        post_event_1.set_next_recurrent_event_date

        expect(post_event_1.starts_at).to eq_time(Time.zone.parse("2020-10-08 19:00"))
      end
    end
  end

  describe "resetting invitees on recurrence advance" do
    fab!(:going_once_user, :user)
    fab!(:going_recurring_user, :user)

    before { post_event_1.update!(recurrence: "every_week") }

    it "keeps the series RSVP while editing the first future occurrence" do
      event = Fabricate(:event, original_starts_at: 1.day.from_now, recurrence: "every_week")
      invitee =
        DiscourseEvents::Events::Invitee.create_attendance!(
          going_recurring_user.id,
          event.id,
          :going,
          recurring: true,
        )
      DiscourseEvents::Events::OccurrenceResponse.respond!(
        event:,
        guardian: going_recurring_user.guardian,
        starts_at: event.starts_at,
        status: "not_going",
      )

      event.update!(original_ends_at: event.starts_at + 3.hours)
      expect(invitee.reload).to be_recurring
      expect(invitee.status).to eq(DiscourseEvents::Events::Invitee.statuses[:not_going])

      event.update!(original_starts_at: event.starts_at + 1.hour)
      expect(invitee.reload.status).to eq(DiscourseEvents::Events::Invitee.statuses[:not_going])
      expect(invitee).to be_recurring
    end

    it "clears non-recurring going invitees and keeps recurring ones" do
      DiscourseEvents::Events::Invitee.create_attendance!(
        going_once_user.id,
        post_event_1.id,
        :going,
      )
      DiscourseEvents::Events::Invitee.create_attendance!(
        going_recurring_user.id,
        post_event_1.id,
        :going,
        recurring: true,
      )

      post_event_1.set_next_recurrent_event_date

      once = post_event_1.invitees.find_by(user_id: going_once_user.id)
      recurring = post_event_1.invitees.find_by(user_id: going_recurring_user.id)

      expect(once.status).to be_nil
      expect(recurring.status).to eq(DiscourseEvents::Events::Invitee.statuses[:going])
      expect(recurring.recurring).to eq(true)
    end
  end

  it "keeps adjacent daily responses distinct across a date-line timezone change" do
    first = Time.find_zone!("Pacific/Kiritimati").local(2020, 9, 16, 19)
    event =
      Fabricate(
        :event,
        recurrence: "every_day",
        timezone: "Pacific/Kiritimati",
        original_starts_at: first,
      )
    guest = Fabricate(:user)
    responses = DiscourseEvents::Events::OccurrenceResponse
    responses.respond!(event:, guardian: guest.guardian, starts_at: first + 1.day, status: "going")
    responses.respond!(
      event:,
      guardian: guest.guardian,
      starts_at: first + 2.days,
      status: "interested",
    )
    keys = [first + 1.day, first + 2.days].map { |start| event.occurrence_key(start) }

    event.update!(timezone: "Pacific/Honolulu", original_starts_at: first + 1.day)

    answers =
      keys.map do |key|
        start = event.resolve_occurrence(key:).fetch(:starts_at)
        [start, responses.attendance(event, start).pick("effective.status")]
      end
    statuses = DiscourseEvents::Events::Invitee.statuses
    expect(answers).to eq(
      [[first + 2.days, statuses[:going]], [first + 3.days, statuses[:interested]]],
    )
    expect(event.resolve_occurrence(starts_at: first + 2.days)).to be_nil
  end

  it "uses the nominal UTC date for all-day links and the latest schedule for rollover" do
    start = Time.utc(2021, 3, 8)
    event =
      Fabricate(
        :event,
        recurrence: "every_week",
        all_day: true,
        timezone: "America/New_York",
        original_starts_at: start,
      )
    stale_event = DiscourseEvents::Events::Event.find(event.id)
    key = event.occurrence_key(start)
    expect(key).to end_with("2021-03-08")
    next_start =
      event.recurring_occurrences(after: start + 1.second, limit: 1).first.fetch(:starts_at)
    expect(next_start).to eq_time(start + 1.week)

    event.update!(original_starts_at: start + 1.day)
    stale_event.set_next_recurrent_event_date
    expect(stale_event.reload.starts_at).to eq_time(start + 1.day)
    expect(stale_event.resolve_occurrence(key:)).to be_nil
  end

  context "when the recurring event is closed" do
    before { post_event_1.update!(recurrence: "every_week", closed: true) }

    it "does not generate the next occurrence" do
      initial_starts_at = post_event_1.starts_at
      post_event_1.set_next_recurrent_event_date

      expect(post_event_1.starts_at).to eq_time(initial_starts_at)
    end

    it "does not schedule a topic bump" do
      post_event_1.update!(reminders: "bumpTopic.10.minutes")

      expect { post_event_1.set_topic_bump }.not_to change {
        Jobs::DiscoursePostEventBumpTopic.jobs.size
      }
    end
  end
end
