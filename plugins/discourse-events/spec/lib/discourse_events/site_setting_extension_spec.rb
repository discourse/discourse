# frozen_string_literal: true

RSpec.describe DiscourseEvents::SiteSettingExtension do
  fab!(:admin)

  before do
    SiteSetting.discourse_events_enabled = true
    SiteSetting.discourse_post_event_enabled = true
    SiteSetting.discourse_post_event_recurring_topic_mode = "reuse_topic"
  end

  it "emits an actor-aware event when the recurring topic mode is changed with set_and_log" do
    events =
      DiscourseEvent.track_events do
        SiteSetting.set_and_log(
          :discourse_post_event_recurring_topic_mode,
          "create_next_topic",
          admin,
        )
      end

    event =
      events.find do |entry|
        entry[:event_name] == :discourse_post_event_recurring_topic_mode_changed_by_user
      end

    expect(event).to be_present
    expect(event[:params]).to eq(["reuse_topic", "create_next_topic", admin])
    expect(SiteSetting.discourse_post_event_recurring_topic_mode).to eq("create_next_topic")
  end

  it "does not emit an actor-aware event when the value does not change" do
    events =
      DiscourseEvent.track_events do
        SiteSetting.set_and_log(:discourse_post_event_recurring_topic_mode, "reuse_topic", admin)
      end

    expect(
      events.any? do |entry|
        entry[:event_name] == :discourse_post_event_recurring_topic_mode_changed_by_user
      end,
    ).to eq(false)
  end

  it "enqueues a notification job when the recurring topic default changes" do
    expect_enqueued_with(
      job: :discourse_post_event_notify_recurring_topic_mode_changed,
      args: {
        previous_value: "reuse_topic",
        new_value: "create_next_topic",
      },
    ) do
      SiteSetting.set_and_log(
        :discourse_post_event_recurring_topic_mode,
        "create_next_topic",
        admin,
      )
    end
  end

  it "does not attribute direct setting assignment to a user" do
    events =
      DiscourseEvent.track_events do
        SiteSetting.discourse_post_event_recurring_topic_mode = "create_next_topic"
      end

    expect(
      events.any? do |entry|
        entry[:event_name] == :discourse_post_event_recurring_topic_mode_changed_by_user
      end,
    ).to eq(false)
  end
end
