# frozen_string_literal: true

describe DiscourseEvents::Calendar::Extractor do
  before do
    Jobs.run_immediately!
    SiteSetting.discourse_events_enabled = true
  end

  let(:raw) { "[calendar]\n[/calendar]" }
  let(:calendar_post) { create_post(raw: raw) }

  it "defaults to dynamic" do
    expect(calendar_post.reload.custom_fields[DiscourseEvents::CALENDAR_CUSTOM_FIELD]).to eq(
      "dynamic",
    )
  end

  # Core cooks to validate, to save and to post-process
  it "does not cook posts without a calendar" do
    allow(PrettyText).to receive(:cook).and_call_original

    create_post(raw: "No events here")

    expect(PrettyText).to have_received(:cook)
      .with(start_with("No events here"), any_args)
      .exactly(3)
      .times
  end

  context "when a onebox contains a calendar" do
    before do
      onebox = '<div class="calendar" data-calendar-type="static"></div>'
      Oneboxer.stubs(:cached_onebox).returns(onebox)
      Oneboxer.stubs(:onebox).returns(onebox)
    end

    it "keeps the calendar of the post" do
      post = create_post(raw: "#{raw}\n\nhttps://example.com/calendar")

      expect(post.reload.cooked).to include('data-calendar-type="static"')
      expect(post.custom_fields[DiscourseEvents::CALENDAR_CUSTOM_FIELD]).to eq("dynamic")

      PostDestroyer.new(Discourse.system_user, post, context: "test").destroy
      PostDestroyer.new(Discourse.system_user, post.reload, context: "test").recover

      expect(post.reload.custom_fields[DiscourseEvents::CALENDAR_CUSTOM_FIELD]).to eq("dynamic")
    end

    it "does not add a calendar to a post without one" do
      post = create_post(raw: "https://example.com/calendar")

      expect(post.reload.cooked).to include('data-calendar-type="static"')
      expect(post.custom_fields).not_to include(DiscourseEvents::CALENDAR_CUSTOM_FIELD)
    end
  end

  it "adds an entry with a single date event" do
    post =
      create_post(
        topic: calendar_post.topic,
        raw: 'Rome [date="2018-06-05" timezone="Europe/Paris"]',
      )

    calendar_event = DiscourseEvents::Calendar::Event.find_by(post_id: post.id)
    expect(calendar_event.description).to eq("Rome")
    expect(calendar_event.start_date).to eq("2018-06-05T00:00:00+02:00")
    expect(calendar_event.end_date).to eq(nil)
    expect(calendar_event.username).to eq(post.user.username)
  end

  it "adds an entry with a single date/time event" do
    post = create_post(topic: calendar_post.topic, raw: 'Rome [date="2018-06-05" time="12:34:56"]')

    calendar_event = DiscourseEvents::Calendar::Event.find_by(post_id: post.id)
    expect(calendar_event.description).to eq("Rome")
    expect(calendar_event.start_date).to eq("2018-06-05T12:34:56Z")
    expect(calendar_event.end_date).to eq("2018-06-05T13:34:56Z")
    expect(calendar_event.username).to eq(post.user.username)
  end

  it "adds an entry with a range event" do
    post =
      create_post(
        topic: calendar_post.topic,
        raw:
          'Rome [date="2018-06-05" timezone="Europe/Paris"] → [date="2018-06-08" timezone="Europe/Paris"]',
      )

    calendar_event = DiscourseEvents::Calendar::Event.find_by(post_id: post.id)
    expect(calendar_event.description).to eq("Rome")
    expect(calendar_event.start_date).to eq("2018-06-05T00:00:00+02:00")
    expect(calendar_event.end_date).to eq("2018-06-08T00:00:00+02:00")
    expect(calendar_event.username).to eq(post.user.username)
  end

  it "removes the calendar event when its post is deleted" do
    event_post =
      create_post(topic: calendar_post.topic, raw: 'Rome [date="2018-06-05" time="12:34:56"]')

    expect(DiscourseEvents::Calendar::Event.where(post_id: event_post.id)).to exist

    PostDestroyer.new(Fabricate(:admin), event_post).destroy

    expect(event_post.reload).to be_trashed
    expect(DiscourseEvents::Calendar::Event.where(post_id: event_post.id)).not_to exist
  end

  it "raises an error when there are more than 2 dates" do
    expect {
      create_post(
        topic: calendar_post.topic,
        raw: 'Rome [date="2018-06-05"] → [date="2018-06-08"] [date="2018-06-09"]',
      )
    }.to raise_error(StandardError, I18n.t("discourse_events.more_than_two_dates"))
  end

  it "raises an error when the calendar is not in first post" do
    expect { create_post(topic: calendar_post.topic, raw: raw) }.to raise_error(
      StandardError,
      I18n.t("discourse_events.calendar_must_be_in_first_post"),
    )
  end

  it "raises an error when there are more than 1 calendar" do
    expect { create_post(raw: "#{raw}\n#{raw}") }.to raise_error(
      StandardError,
      I18n.t("discourse_events.more_than_one_calendar"),
    )
  end

  describe "with all day event start and end time" do
    before do
      SiteSetting.all_day_event_start_time = "07:00"
      SiteSetting.all_day_event_end_time = "18:00"
    end

    it "adds an entry with a single date event" do
      post =
        create_post(
          topic: calendar_post.topic,
          raw: 'Rome [date="2018-06-05" timezone="Europe/Paris"]',
        )

      calendar_event = DiscourseEvents::Calendar::Event.find_by(post_id: post.id)
      expect(calendar_event.description).to eq("Rome")
      expect(calendar_event.start_date).to eq("2018-06-05T07:00:00+02:00")
      expect(calendar_event.end_date).to eq("2018-06-05T18:00:00+02:00")
      expect(calendar_event.username).to eq(post.user.username)
    end

    it "adds an entry with a single date/time event" do
      post =
        create_post(topic: calendar_post.topic, raw: 'Rome [date="2018-06-05" time="12:34:56"]')

      calendar_event = DiscourseEvents::Calendar::Event.find_by(post_id: post.id)
      expect(calendar_event.description).to eq("Rome")
      expect(calendar_event.start_date).to eq("2018-06-05T12:34:56Z")
      expect(calendar_event.end_date).to eq("2018-06-05T13:34:56Z")
      expect(calendar_event.username).to eq(post.user.username)
    end

    it "adds an entry with a range event" do
      post =
        create_post(
          topic: calendar_post.topic,
          raw:
            'Rome [date="2018-06-05" timezone="Europe/Paris"] → [date="2018-06-08" timezone="Europe/Paris"]',
        )

      calendar_event = DiscourseEvents::Calendar::Event.find_by(post_id: post.id)
      expect(calendar_event.description).to eq("Rome")
      expect(calendar_event.start_date).to eq("2018-06-05T07:00:00+02:00")
      expect(calendar_event.end_date).to eq("2018-06-08T18:00:00+02:00")
      expect(calendar_event.username).to eq(post.user.username)
    end
  end
end
