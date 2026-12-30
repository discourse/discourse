# frozen_string_literal: true

RSpec.describe "Recurring Event calendar history" do
  fab!(:author) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:category)

  before do
    SiteSetting.discourse_events_enabled = true
    SiteSetting.discourse_post_event_enabled = true
    SiteSetting.discourse_post_event_allowed_on_groups = Group::AUTO_GROUPS[:trust_level_0].to_s
    SiteSetting.discourse_post_event_recurring_topic_mode = "reuse_topic"
  end

  it "preserves historical calendar occurrences after switching to successor-topic mode" do
    freeze_time Time.utc(2026, 11, 1, 12)

    post =
      PostCreator.create!(
        author,
        title: "Weekly calendar history",
        category: category.id,
        raw: <<~RAW,
        [event start="2026-11-02 12:00" end="2026-11-02 13:00" status="public" timezone="UTC" recurrence="every_week"]
        Weekly meeting.
        [/event]
      RAW
      )

    job = Jobs::DiscourseCalendar::MonitorEventDates.new

    freeze_time Time.utc(2026, 11, 2, 14)
    job.execute({})

    freeze_time Time.utc(2026, 11, 9, 14)
    job.execute({})

    event = post.reload.event

    expect(event.event_dates.where.not(finished_at: nil).count).to eq(2)

    historical_range = {
      after: "2026-11-01T00:00:00Z",
      before: "2026-11-15T00:00:00Z",
      include_ongoing: true,
      category_id: category.id,
    }

    sign_in(author)

    get "/discourse-post-event/events.json", params: historical_range

    expect(response).to have_http_status(:ok)

    historical_occurrences = response.parsed_body["events"].flat_map { |e| e["occurrences"] }

    expected_starts = [Time.utc(2026, 11, 2, 12), Time.utc(2026, 11, 9, 12)]

    expect(historical_occurrences.map { |o| Time.iso8601(o["starts_at"]) }.sort).to eq(
      expected_starts,
    )

    get "/discourse-post-event/events.ics", params: historical_range

    expect(response).to have_http_status(:ok)

    historical_ics_starts = response.body.lines.grep(/^DTSTART[;:]/).map(&:strip).sort

    historical_ics_uids = response.body.lines.grep(/^UID:/).map(&:strip).sort

    expect(historical_ics_starts.size).to eq(2)
    expect(historical_ics_uids.size).to eq(2)
    expect(historical_ics_uids.uniq.size).to eq(2)

    final_invitee =
      DiscourseEvents::Events::Invitee.create_attendance!(
        author.id,
        event.id,
        :going,
        recurring: false,
      )

    final_invitee_before = final_invitee.attributes.slice("status", "recurring", "notified")

    original_event_date_ids = event.event_dates.pluck(:id).sort

    SiteSetting.discourse_post_event_recurring_topic_mode = "create_next_topic"

    freeze_time Time.utc(2026, 11, 16, 14)

    expect { job.execute({}) }.to change(Topic, :count).by(1)

    archived_event = post.reload.event

    expect(archived_event.recurrence).to eq("every_week")
    expect(archived_event.original_starts_at).to eq_time(Time.utc(2026, 11, 2, 12))
    expect(archived_event.recurrence_until).to eq_time(Time.utc(2026, 11, 16, 12))
    expect(archived_event.starts_at).to eq_time(Time.utc(2026, 11, 16, 12))
    expect(archived_event.event_dates.pending).to be_empty
    expect(archived_event).to be_expired
    expect(post.raw).to include("recurrence-until=")
    expect(archived_event.event_dates.pluck(:id).sort).to eq(original_event_date_ids)

    # Rebaking must not reactivate the completed recurrence.
    post.reload.rebake!

    archived_event = post.reload.event

    expect(archived_event.recurrence).to eq("every_week")
    expect(archived_event.recurrence_until).to eq_time(Time.utc(2026, 11, 16, 12))
    expect(archived_event.event_dates.pending).to be_empty
    expect(archived_event.event_dates.pluck(:id).sort).to eq(original_event_date_ids)

    expect(final_invitee.reload.attributes.slice("status", "recurring", "notified")).to eq(
      final_invitee_before,
    )

    expect { job.execute({}) }.not_to change(Topic, :count)

    # A final-occurrence RSVP must not include earlier occurrences
    # in the attendee's personal calendar.
    get "/discourse-post-event/events.json",
        params: historical_range.merge(attending_user: author.username)

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body["events"].flat_map { |e| e["occurrences"] }).to be_empty

    get "/discourse-post-event/events.json",
        params:
          historical_range.merge(
            attending_user: author.username,
            after: "2026-11-16T00:00:00Z",
            before: "2026-11-17T00:00:00Z",
          )

    expect(response).to have_http_status(:ok)

    expect(
      response.parsed_body["events"]
        .flat_map { |e| e["occurrences"] }
        .map { |o| Time.iso8601(o["starts_at"]) },
    ).to eq([Time.utc(2026, 11, 16, 12)])

    get "/discourse-post-event/events.json", params: historical_range

    expect(response).to have_http_status(:ok)

    historical_occurrences = response.parsed_body["events"].flat_map { |e| e["occurrences"] }

    expect(historical_occurrences.map { |o| Time.iso8601(o["starts_at"]) }.sort).to eq(
      expected_starts,
    )

    get "/discourse-post-event/events.ics", params: historical_range

    expect(response).to have_http_status(:ok)

    expect(response.body.lines.grep(/^DTSTART[;:]/).map(&:strip).sort).to eq(historical_ics_starts)

    expect(response.body.lines.grep(/^UID:/).map(&:strip).sort).to eq(historical_ics_uids)

    # A single-occurrence RSVP must not expose the final
    # archived occurrence outside the requested calendar range.
    expanded =
      DiscourseEvents::Events::Action::ExpandOccurrences.call(
        event: post.reload.event,
        after: Time.utc(2026, 11, 1),
        before: Time.utc(2026, 11, 15),
        current_occurrence_only: true,
      )

    expect(expanded[:occurrences]).to be_empty

    expanded =
      DiscourseEvents::Events::Action::ExpandOccurrences.call(
        event: post.reload.event,
        after: Time.utc(2026, 11, 16),
        before: Time.utc(2026, 11, 17),
        current_occurrence_only: true,
      )

    expect(expanded[:occurrences]).to eq(
      [{ starts_at: Time.utc(2026, 11, 16, 12), ends_at: Time.utc(2026, 11, 16, 13) }],
    )

    # Archive the first successor as well.
    freeze_time Time.utc(2026, 11, 23, 14)

    expect { job.execute({}) }.to change(Topic, :count).by(1)

    full_range = historical_range.merge(before: "2026-12-01T00:00:00Z")

    get "/discourse-post-event/events.json", params: full_range

    expect(response).to have_http_status(:ok)

    events = response.parsed_body["events"]

    occurrences =
      events.flat_map do |serialized_event|
        serialized_event["occurrences"].map do |occurrence|
          {
            topic_id: serialized_event.dig("post", "topic", "id"),
            starts_at: Time.iso8601(occurrence["starts_at"]),
          }
        end
      end

    expect(occurrences.pluck(:starts_at).sort).to eq(
      [
        Time.utc(2026, 11, 2, 12),
        Time.utc(2026, 11, 9, 12),
        Time.utc(2026, 11, 16, 12),
        Time.utc(2026, 11, 23, 12),
        Time.utc(2026, 11, 30, 12),
      ],
    )

    original_occurrences =
      occurrences.select { |occurrence| occurrence[:topic_id] == post.topic_id }

    expect(original_occurrences.pluck(:starts_at).sort).to eq(
      [Time.utc(2026, 11, 2, 12), Time.utc(2026, 11, 9, 12), Time.utc(2026, 11, 16, 12)],
    )

    expect(occurrences.pluck(:topic_id).uniq.size).to eq(3)

    first_successor_topic_id =
      occurrences
        .find { |occurrence| occurrence[:starts_at] == Time.utc(2026, 11, 23, 12) }
        .fetch(:topic_id)

    first_successor_post = Post.find_by!(topic_id: first_successor_topic_id, post_number: 1)

    expect(first_successor_post.event.recurrence).to be_nil
    expect(first_successor_post.event.recurrence_until).to be_nil
    expect(post.reload.event.recurrence).to eq("every_week")

    # This regression advances time by several weeks. Allow the
    # author to edit older posts so ordinary editing restrictions
    # do not obscure the historical recurrence lifecycle.
    SiteSetting.post_edit_time_limit = 0

    expect(author.guardian.can_create_discourse_post_event?).to eq(true)
    expect(author.guardian.can_edit_post?(post.reload)).to eq(true)
    expect(author.guardian.can_act_on_discourse_post_event?(post.event)).to eq(true)

    # Ordinary content edits must preserve historical recurrence.
    post.reload
    original_schedule =
      post.event.attributes.slice(
        "original_starts_at",
        "original_ends_at",
        "recurrence",
        "recurrence_until",
        "timezone",
      )

    edited_raw = post.raw.sub("Weekly meeting.", "Updated weekly meeting notes.")

    expect(edited_raw).not_to eq(post.raw)

    revised = PostRevisor.new(post).revise!(author, { raw: edited_raw }, bypass_bump: true)

    expect(revised).to eq(true),
    -> do
      {
        post_errors: post.errors.full_messages,
        topic_errors: post.topic.errors.full_messages,
        event_errors: post.event&.errors&.full_messages,
        original_raw: post.raw,
        attempted_raw: edited_raw,
      }.inspect
    end

    expect(post.reload.event.attributes.slice(*original_schedule.keys)).to eq(original_schedule)
    expect(post.event.event_dates.pending).to be_empty

    # Explicit rescheduling must not retain the obsolete calendar rule.
    rescheduled_raw =
      post
        .raw
        .gsub(/\s+(?:recurrence|recurrenceUntil|recurrence-until)=(?:"[^"]*"|[^\s\]]+)/, "")
        .sub(/start=(?:"[^"]*"|[^\s\]]+)/, 'start="2026-12-07 12:00"')
        .sub(/end=(?:"[^"]*"|[^\s\]]+)/, 'end="2026-12-07 13:00"')

    expect(
      PostRevisor.new(post).revise!(author, { raw: rescheduled_raw }, bypass_bump: true),
    ).to eq(true)

    expect(post.reload.event.original_starts_at).to eq_time(Time.utc(2026, 12, 7, 12))

    expect(post.event.recurrence).to be_nil
    expect(post.event.recurrence_until).to be_nil
  end

  it "preserves calendar occurrences without corresponding EventDate records" do
    freeze_time Time.utc(2026, 11, 1, 12)

    post =
      PostCreator.create!(
        author,
        title: "Weekly meeting with missed occurrence",
        category: category.id,
        raw: <<~RAW,
        [event start="2026-11-02 12:00" end="2026-11-02 13:00" status="public" timezone="UTC" recurrence="every_week"]
        Weekly meeting.
        [/event]
      RAW
      )

    job = Jobs::DiscourseCalendar::MonitorEventDates.new

    # Simulate the monitor not running until after 9 November.
    freeze_time Time.utc(2026, 11, 10, 14)
    job.execute({})

    event = post.reload.event

    expect(event.event_dates.pluck(:starts_at)).not_to include(Time.utc(2026, 11, 9, 12))

    expect(event.event_dates.pending.sole.starts_at).to eq_time(Time.utc(2026, 11, 16, 12))

    sign_in(author)

    range = {
      after: "2026-11-01T00:00:00Z",
      before: "2026-11-15T00:00:00Z",
      include_ongoing: true,
      category_id: category.id,
    }

    get "/discourse-post-event/events.json", params: range

    expect(response).to have_http_status(:ok)

    expected_starts = [Time.utc(2026, 11, 2, 12), Time.utc(2026, 11, 9, 12)]

    expect(
      response.parsed_body["events"]
        .flat_map { |e| e["occurrences"] }
        .map { |o| Time.iso8601(o["starts_at"]) }
        .sort,
    ).to eq(expected_starts)

    SiteSetting.discourse_post_event_recurring_topic_mode = "create_next_topic"

    freeze_time Time.utc(2026, 11, 16, 14)

    expect { job.execute({}) }.to change(Topic, :count).by(1)

    get "/discourse-post-event/events.json", params: range

    expect(response).to have_http_status(:ok)

    expect(
      response.parsed_body["events"]
        .flat_map { |e| e["occurrences"] }
        .map { |o| Time.iso8601(o["starts_at"]) }
        .sort,
    ).to eq(expected_starts)
  end

  it "preserves historical local meeting times across daylight saving changes" do
    freeze_time Time.utc(2026, 10, 18, 12)

    post =
      PostCreator.create!(
        author,
        title: "Weekly meeting across British Summer Time",
        category: category.id,
        raw: <<~RAW,
        [event start="2026-10-19 12:00" end="2026-10-19 13:00" status="public" timezone="Europe/London" recurrence="every_week"]
        Weekly meeting.
        [/event]
      RAW
      )

    job = Jobs::DiscourseCalendar::MonitorEventDates.new

    freeze_time Time.utc(2026, 10, 19, 14)
    job.execute({})

    freeze_time Time.utc(2026, 10, 26, 14)
    job.execute({})

    sign_in(author)

    range = {
      after: "2026-10-18T00:00:00Z",
      before: "2026-11-01T00:00:00Z",
      include_ongoing: true,
      category_id: category.id,
    }

    get "/discourse-post-event/events.json", params: range

    expect(response).to have_http_status(:ok)

    expected_starts = [Time.utc(2026, 10, 19, 11), Time.utc(2026, 10, 26, 12)]

    expect(
      response.parsed_body["events"]
        .flat_map { |e| e["occurrences"] }
        .map { |o| Time.iso8601(o["starts_at"]) }
        .sort,
    ).to eq(expected_starts)

    SiteSetting.discourse_post_event_recurring_topic_mode = "create_next_topic"

    freeze_time Time.utc(2026, 11, 2, 14)

    expect { job.execute({}) }.to change(Topic, :count).by(1)
    expect(post.reload.event.recurrence).to eq("every_week")

    get "/discourse-post-event/events.json", params: range

    expect(response).to have_http_status(:ok)

    expect(
      response.parsed_body["events"]
        .flat_map { |e| e["occurrences"] }
        .map { |o| Time.iso8601(o["starts_at"]) }
        .sort,
    ).to eq(expected_starts)
  end

  it "preserves historical all-day calendar dates across DST" do
    freeze_time Time.utc(2026, 3, 20, 12)

    post =
      PostCreator.create!(
        author,
        title: "Historical all-day meeting across DST",
        category: category.id,
        raw: <<~RAW,
        [event start="2026-03-21" all-day="true" status="public" timezone="Europe/London" recurrence="every_week"]
        Weekly meeting.
        [/event]
      RAW
      )

    job = Jobs::DiscourseCalendar::MonitorEventDates.new

    freeze_time Time.utc(2026, 3, 22, 12)
    job.execute({})

    freeze_time Time.utc(2026, 3, 29, 12)
    job.execute({})

    sign_in(author)

    range = {
      after: "2026-03-20T00:00:00Z",
      before: "2026-04-03T00:00:00Z",
      include_ongoing: true,
      category_id: category.id,
    }

    get "/discourse-post-event/events.json", params: range

    expect(response).to have_http_status(:ok)

    historical_occurrences = response.parsed_body["events"].flat_map { |e| e["occurrences"] }

    expect(historical_occurrences.pluck("starts_at")).to eq(%w[2026-03-21 2026-03-28])

    SiteSetting.discourse_post_event_recurring_topic_mode = "create_next_topic"

    get "/discourse-post-event/events.json", params: range.merge(before: "2026-04-07T00:00:00Z")

    expect(response).to have_http_status(:ok)

    before_archival_dates =
      response.parsed_body["events"].flat_map { |e| e["occurrences"] }.pluck("starts_at").sort

    expect(before_archival_dates.size).to eq(3)

    freeze_time Time.utc(2026, 4, 5, 12)

    expect { job.execute({}) }.to change(Topic, :count).by(1)
    expect(post.reload.event.recurrence).to eq("every_week")

    get "/discourse-post-event/events.json", params: range

    expect(response).to have_http_status(:ok)

    expect(response.parsed_body["events"].flat_map { |e| e["occurrences"] }).to eq(
      historical_occurrences,
    )

    get "/discourse-post-event/events.json", params: range.merge(before: "2026-04-07T00:00:00Z")

    expect(response).to have_http_status(:ok)

    expect(
      response.parsed_body["events"].flat_map { |e| e["occurrences"] }.pluck("starts_at").sort,
    ).to eq(before_archival_dates)
  end

  it "allows an authorized author to re-establish a completed recurrence" do
    freeze_time Time.utc(2026, 11, 1, 12)

    SiteSetting.post_edit_time_limit = 0

    post =
      PostCreator.create!(
        author,
        title: "Re-established recurring meeting",
        category: category.id,
        raw: <<~RAW,
        [event start="2026-11-02 12:00" end="2026-11-02 13:00" status="public" timezone="UTC" recurrence="every_week"]
        Weekly meeting.
        [/event]
      RAW
      )

    job = Jobs::DiscourseCalendar::MonitorEventDates.new

    freeze_time Time.utc(2026, 11, 2, 14)
    job.execute({})

    SiteSetting.discourse_post_event_recurring_topic_mode = "create_next_topic"

    freeze_time Time.utc(2026, 11, 9, 14)

    expect { job.execute({}) }.to change(Topic, :count).by(1)

    post.reload

    expect(post.event.recurrence).to eq("every_week")
    expect(post.event).to be_expired
    expect(author.guardian.can_act_on_discourse_post_event?(post.event)).to eq(true)
    expect(author.guardian.can_create_topic_on_category?(category)).to eq(true)

    original_start = post.event.original_starts_at
    original_end = post.event.original_ends_at

    recurring_raw =
      post.raw.gsub(/\s+(?:recurrenceUntil|recurrence-until)=(?:"[^"]*"|[^\s\]]+)/, "")

    expect(PostRevisor.new(post).revise!(author, { raw: recurring_raw }, bypass_bump: true)).to eq(
      true,
    )

    event = post.reload.event

    expect(event.recurrence).to eq("every_week")
    expect(event.original_starts_at).to eq_time(original_start)
    expect(event.original_ends_at).to eq_time(original_end)
    expect(event.recurrence_until).to be_nil
    expect(event.event_dates.pending).not_to be_empty
  end
end
