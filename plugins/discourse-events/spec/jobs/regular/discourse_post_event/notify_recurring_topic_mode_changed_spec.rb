# frozen_string_literal: true

describe Jobs::DiscoursePostEventNotifyRecurringTopicModeChanged do
  let(:previous_value) { "reuse_topic" }
  let(:new_value) { "create_next_topic" }
  let(:author) { Fabricate(:user) }
  let(:override_owner) { Fabricate(:user) }

  let(:event) do
    Fabricate(
      :event,
      user: author,
      recurrence: "every_week",
      recurring_topic_mode: previous_value,
      recurring_topic_mode_overridden_by: override_owner,
      recurring_topic_mode_notify_on_site_default_change: true,
    )
  end

  before do
    SiteSetting.discourse_events_enabled = true
    SiteSetting.discourse_post_event_enabled = true
    SiteSetting.discourse_post_event_recurring_topic_mode = "reuse_topic"
  end

  def execute_job(previous_value: "reuse_topic", new_value: "create_next_topic")
    SiteSetting.discourse_post_event_recurring_topic_mode = new_value

    described_class.new.execute(previous_value: previous_value, new_value: new_value)
  end

  def change_default_without_refresh(value)
    name = :discourse_post_event_recurring_topic_mode
    db_value, data_type = SiteSetting.type_supervisor.to_db_value(name, value)
    SiteSetting.provider.save(name, db_value, data_type)
  end

  describe "#execute" do
    it "notifies recipients when the cached default has not yet refreshed" do
      event

      change_default_without_refresh(new_value)

      expect(SiteSetting.discourse_post_event_recurring_topic_mode).to eq(previous_value)

      SystemMessage
        .expects(:create_from_system_user)
        .with(
          author,
          :discourse_post_event_recurring_topic_mode_changed,
          events: "- #{event.post.full_url}",
        )
        .once

      SystemMessage
        .expects(:create_from_system_user)
        .with(
          override_owner,
          :discourse_post_event_recurring_topic_mode_changed,
          events: "- #{event.post.full_url}",
        )
        .once

      described_class.new.execute(previous_value: previous_value, new_value: new_value)
    end

    it "skips a stale job even when the cached default still matches its new value" do
      event

      SiteSetting.discourse_post_event_recurring_topic_mode = new_value
      change_default_without_refresh(previous_value)

      expect(SiteSetting.discourse_post_event_recurring_topic_mode).to eq(new_value)

      SystemMessage.expects(:create_from_system_user).never

      described_class.new.execute(previous_value: previous_value, new_value: new_value)
    end

    it "does not notify when the site default changes again before the job runs" do
      event

      SiteSetting.discourse_post_event_recurring_topic_mode = new_value
      SiteSetting.discourse_post_event_recurring_topic_mode = previous_value

      SystemMessage.expects(:create_from_system_user).never

      described_class.new.execute(previous_value: previous_value, new_value: new_value)
    end

    it "notifies the original author even when they are the admin changing the default and the override owner has opted out" do
      admin_author = Fabricate(:user, admin: true, refresh_auto_groups: true)
      override_owner = Fabricate(:user)

      event =
        Fabricate(
          :event,
          user: admin_author,
          recurrence: "every_week",
          recurring_topic_mode: previous_value,
          recurring_topic_mode_overridden_by: override_owner,
          recurring_topic_mode_notify_on_site_default_change: false,
        )

      SystemMessage
        .expects(:create_from_system_user)
        .with(
          admin_author,
          :discourse_post_event_recurring_topic_mode_changed,
          events: "- #{event.post.full_url}",
        )
        .once

      SystemMessage
        .expects(:create_from_system_user)
        .with(override_owner, :discourse_post_event_recurring_topic_mode_changed, events: anything)
        .never

      execute_job
    end

    it "creates a real system private message for the original author when the override owner has opted out" do
      admin_author = Fabricate(:user, admin: true, refresh_auto_groups: true)
      override_owner = Fabricate(:user)

      event =
        Fabricate(
          :event,
          user: admin_author,
          recurrence: "every_week",
          recurring_topic_mode: previous_value,
          recurring_topic_mode_overridden_by: override_owner,
          recurring_topic_mode_notify_on_site_default_change: false,
        )

      expect { execute_job }.to change { Topic.private_messages.count }.by(1)

      topic =
        Topic
          .private_messages
          .joins(:topic_allowed_users)
          .where(topic_allowed_users: { user_id: admin_author.id })
          .order(id: :desc)
          .first

      expect(topic).to be_present
      expect(topic.title).to eq("Recurring event topic default changed")
      expect(topic.subtype).to eq(TopicSubtype.system_message)
      expect(topic.allowed_users.pluck(:user_id)).to contain_exactly(
        admin_author.id,
        Discourse.system_user.id,
      )

      message = topic.first_post

      expect(message.user).to eq(Discourse.system_user)
      expect(message.raw).to include(
        "The site-wide default for recurring event topics has changed.",
        event.post.full_url,
        "To change an individual override, edit the event's first post.",
      )

      expect(
        Topic
          .private_messages
          .joins(:topic_allowed_users)
          .where(topic_allowed_users: { user_id: override_owner.id }),
      ).to be_empty
    end

    it "sends only one message when the original author is also the override owner" do
      event =
        Fabricate(
          :event,
          user: author,
          recurrence: "every_week",
          recurring_topic_mode: previous_value,
          recurring_topic_mode_overridden_by: author,
          recurring_topic_mode_notify_on_site_default_change: true,
        )

      SystemMessage
        .expects(:create_from_system_user)
        .with(
          author,
          :discourse_post_event_recurring_topic_mode_changed,
          events: "- #{event.post.full_url}",
        )
        .once

      execute_job
    end

    it "notifies both the original author and override owner when notifications are enabled" do
      SystemMessage
        .expects(:create_from_system_user)
        .with(
          author,
          :discourse_post_event_recurring_topic_mode_changed,
          events: "- #{event.post.full_url}",
        )
        .once

      SystemMessage
        .expects(:create_from_system_user)
        .with(
          override_owner,
          :discourse_post_event_recurring_topic_mode_changed,
          events: "- #{event.post.full_url}",
        )
        .once

      execute_job
    end

    it "consolidates multiple affected events into one message per recipient" do
      second_event =
        Fabricate(
          :event,
          user: author,
          recurrence: "every_week",
          recurring_topic_mode: previous_value,
          recurring_topic_mode_overridden_by: override_owner,
          recurring_topic_mode_notify_on_site_default_change: true,
        )

      links =
        [event, second_event].sort_by(&:id).map { |item| "- #{item.post.full_url}" }.join("\n")

      SystemMessage
        .expects(:create_from_system_user)
        .with(author, :discourse_post_event_recurring_topic_mode_changed, events: links)
        .once

      SystemMessage
        .expects(:create_from_system_user)
        .with(override_owner, :discourse_post_event_recurring_topic_mode_changed, events: links)
        .once

      execute_job
    end

    it "does not notify for events that do not use the previous default or are not recurring" do
      Fabricate(
        :event,
        user: author,
        recurrence: "every_week",
        recurring_topic_mode: new_value,
        recurring_topic_mode_overridden_by: override_owner,
      )

      Fabricate(
        :event,
        user: author,
        recurrence: nil,
        recurring_topic_mode: previous_value,
        recurring_topic_mode_overridden_by: override_owner,
      )

      SystemMessage.expects(:create_from_system_user).never

      execute_job
    end
  end
end
