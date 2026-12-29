# frozen_string_literal: true

describe DiscourseEvents::Events::Finder do
  fab!(:current_user, :user)
  fab!(:user)

  subject(:finder) { DiscourseEvents::Events::Finder }

  before do
    Jobs.run_immediately!
    SiteSetting.discourse_post_event_enabled = true
    Group.refresh_automatic_groups!
  end

  it "filters events on hidden posts for strangers but retains author and staff access" do
    event = Fabricate(:event)
    event.post.update!(hidden: true, user: user)
    expect(finder.search(current_user)).to be_empty
    expect(finder.search(nil)).to be_empty
    expect(finder.search(user)).to contain_exactly(event)
    expect(finder.search(Fabricate(:moderator))).to contain_exactly(event)
  end

  describe "by attending user" do
    fab!(:attending_user, :user)
    fab!(:invited_group) { Fabricate(:group, users: [attending_user]) }
    fab!(:public_event) do
      Fabricate(:event, status: DiscourseEvents::Events::Event.statuses[:public])
    end
    fab!(:private_event) do
      Fabricate(
        :event,
        status: DiscourseEvents::Events::Event.statuses[:private],
        raw_invitees: [invited_group.name],
      )
    end
    fab!(:another_event) do
      Fabricate(:event, status: DiscourseEvents::Events::Event.statuses[:public])
    end

    fab!(:attending_public_event) do
      DiscourseEvents::Events::Invitee.create!(
        user: attending_user,
        event: public_event,
        status: DiscourseEvents::Events::Invitee.statuses[:going],
      )
    end

    fab!(:attending_private_event) do
      DiscourseEvents::Events::Invitee.create!(
        user: attending_user,
        event: private_event,
        status: DiscourseEvents::Events::Invitee.statuses[:going],
      )
    end

    fab!(:not_attending_event) do
      DiscourseEvents::Events::Invitee.create!(
        user: attending_user,
        event: another_event,
        status: DiscourseEvents::Events::Invitee.statuses[:not_going],
      )
    end

    it "returns only events the user is attending" do
      expect(
        finder.search(current_user, { attending_user: attending_user.username }),
      ).to match_array([public_event])
    end

    it "includes private events for admin users" do
      current_user.update!(admin: true)
      expect(
        finder.search(current_user, { attending_user: attending_user.username }),
      ).to match_array([public_event, private_event])
    end

    it "includes private events if the searching user belongs to an invited group" do
      invited_group.add(current_user)

      expect(
        finder.search(current_user, { attending_user: attending_user.username }),
      ).to match_array([public_event, private_event])
    end
  end

  context "when the event is associated to a visible post" do
    let(:post1) do
      PostCreator.create!(
        user,
        title: "We should buy a boat",
        raw: "The boat market is quite active lately.",
      )
    end
    let!(:event) { Fabricate(:event, post: post1) }

    it "returns the event" do
      expect(finder.search(current_user)).to match_array([event])
    end
  end

  context "when the event is associated to a visible PM" do
    let(:post1) do
      PostCreator.create!(
        user,
        title: "We should buy a boat",
        raw: "The boat market is quite active lately.",
        archetype: Archetype.private_message,
        target_usernames: "#{current_user.username}",
      )
    end
    let!(:event) { Fabricate(:event, post: post1) }

    it "returns the event" do
      expect(finder.search(current_user)).to match_array([event])
    end
  end

  context "when the event is associated to a not visible PM" do
    let(:another_user) { Fabricate(:user) }
    let(:post1) do
      PostCreator.create!(
        user,
        title: "We should buy a boat",
        raw: "The boat market is quite active lately.",
        archetype: Archetype.private_message,
        target_usernames: "#{another_user.username}",
      )
    end
    let!(:event) { Fabricate(:event, post: post1) }

    it "doesn’t return the event" do
      expect(finder.search(current_user)).to match_array([])
    end
  end

  context "when the event is associated to an unlisted topic" do
    fab!(:admin)
    fab!(:trust_level_4)
    let(:post1) do
      PostCreator.create!(
        user,
        title: "We should buy a boat",
        raw: "The boat market is quite active lately.",
      )
    end
    let!(:event) { Fabricate(:event, post: post1) }

    before { post1.topic.update_column(:visible, false) }

    it "doesn’t return the event for regular users" do
      expect(finder.search(current_user)).to match_array([])
    end

    it "doesn’t return the event for anonymous users" do
      expect(finder.search(nil)).to match_array([])
    end

    it "doesn’t return the event for the topic author" do
      expect(finder.search(user)).to match_array([])
    end

    it "returns the event for staff" do
      expect(finder.search(admin)).to match_array([event])
    end

    it "returns the event for trust level 4 users" do
      expect(finder.search(trust_level_4)).to match_array([event])
    end
  end

  context "when events are filtered" do
    describe "by post_id" do
      let(:post1) do
        PostCreator.create!(
          user,
          title: "We should buy a boat",
          raw: "The boat market is quite active lately.",
        )
      end
      let(:post2) do
        PostCreator.create!(
          user,
          title: "We should buy another boat",
          raw: "The boat market is very active lately.",
        )
      end
      let!(:event1) { Fabricate(:event, post: post1) }
      let!(:event2) { Fabricate(:event, post: post2) }

      it "returns only the specified event" do
        expect(finder.search(current_user, { post_id: post2.id })).to match_array([event2])
      end
    end

    describe "with a limit parameter provided" do
      let!(:event1) { Fabricate(:event) }
      let!(:event2) { Fabricate(:event) }
      let!(:event3) { Fabricate(:event) }

      it "returns the correct number of events" do
        expect(finder.search(current_user, { limit: 2 })).to match_array([event1, event2])
      end
    end

    describe "with a before parameter provided" do
      let!(:event1) { Fabricate(:event, original_starts_at: 2.minutes.from_now) }
      let!(:event2) { Fabricate(:event, original_starts_at: 1.minute.from_now) }
      let!(:event3) { Fabricate(:event, original_starts_at: 2.hours.ago) }

      it "returns the events started before the provided value" do
        expect(finder.search(current_user, { before: event2.starts_at.to_s })).to match_array(
          [event3],
        )
      end
    end

    describe "recurring events date filtering" do
      let!(:recurring_event_june) do
        Fabricate(
          :event,
          original_starts_at: Time.parse("2024-06-15 10:00:00 UTC"),
          recurrence: "every_week",
          recurrence_until: Time.parse("2024-12-31 10:00:00 UTC"),
        )
      end

      let!(:recurring_event_endless) do
        Fabricate(
          :event,
          original_starts_at: Time.parse("2024-06-15 10:00:00 UTC"),
          recurrence: "every_week",
          recurrence_until: nil,
        )
      end

      let!(:non_recurring_event_august) do
        Fabricate(:event, original_starts_at: Time.parse("2024-08-15 10:00:00 UTC"))
      end

      describe "filtering for August events" do
        it "returns recurring events that start before August but recur until after August" do
          results =
            finder.search(
              current_user,
              {
                after: Time.parse("2024-08-01 00:00:00 UTC").to_s,
                before: Time.parse("2024-08-31 23:59:59 UTC").to_s,
              },
            )

          expect(results).to include(recurring_event_june)
          expect(results).to include(non_recurring_event_august)
          expect(results).to include(recurring_event_endless)
        end
      end

      describe "filtering for January next year events" do
        it "returns only endless recurring events and events that recur until after January" do
          results =
            finder.search(
              current_user,
              {
                after: Time.parse("2025-01-01 00:00:00 UTC").to_s,
                before: Time.parse("2025-01-31 23:59:59 UTC").to_s,
              },
            )

          expect(results).not_to include(recurring_event_june)
          expect(results).to include(recurring_event_endless)
          expect(results).not_to include(non_recurring_event_august)
        end
      end
    end

    describe "with after=now" do
      let!(:past_event) { Fabricate(:event, original_starts_at: 2.hours.ago) }
      let!(:future_event) { Fabricate(:event, original_starts_at: 2.hours.from_now) }

      it "resolves 'now' to the current time" do
        results = finder.search(current_user, { after: "now" })
        expect(results).not_to include(past_event)
        expect(results).to include(future_event)
      end
    end

    describe "with include_ongoing" do
      fab!(:past_event) do
        Fabricate(:event, original_starts_at: 2.hours.ago, original_ends_at: 1.hour.ago)
      end
      fab!(:ongoing_event) do
        Fabricate(:event, original_starts_at: 2.hours.ago, original_ends_at: 2.hours.from_now)
      end
      fab!(:future_event) do
        Fabricate(:event, original_starts_at: 2.hours.from_now, original_ends_at: 3.hours.from_now)
      end

      it "includes events that started in the past but have not ended yet" do
        results = finder.search(current_user, { after: "now", include_ongoing: "true" })
        expect(results).not_to include(past_event)
        expect(results).to include(ongoing_event)
        expect(results).to include(future_event)
      end

      it "does not include ongoing events without the flag" do
        results = finder.search(current_user, { after: "now" })
        expect(results).not_to include(past_event)
        expect(results).not_to include(ongoing_event)
        expect(results).to include(future_event)
      end

      it "includes multi-month spanning events when viewing later months" do
        freeze_time DateTime.parse("2025-06-15 12:00")

        spanning_event =
          Fabricate(
            :event,
            original_starts_at: Time.parse("2025-03-01 09:00"),
            original_ends_at: Time.parse("2025-12-01 17:00"),
          )

        results =
          finder.search(
            current_user,
            {
              after: Time.parse("2025-06-01 00:00").to_s,
              before: Time.parse("2025-07-01 00:00").to_s,
              include_ongoing: "true",
            },
          )

        expect(results).to include(spanning_event)
      end

      it "does not include multi-month spanning events that have already ended" do
        freeze_time DateTime.parse("2025-06-15 12:00")

        ended_spanning_event =
          Fabricate(
            :event,
            original_starts_at: Time.parse("2025-01-01 09:00"),
            original_ends_at: Time.parse("2025-05-01 17:00"),
          )

        results =
          finder.search(
            current_user,
            {
              after: Time.parse("2025-06-01 00:00").to_s,
              before: Time.parse("2025-07-01 00:00").to_s,
              include_ongoing: "true",
            },
          )

        expect(results).not_to include(ended_spanning_event)
      end
    end

    describe "expired events" do
      let!(:expired_event) do
        Fabricate(:event, original_starts_at: 2.hours.ago, original_ends_at: 1.hour.ago)
      end

      let!(:current_event) do
        Fabricate(:event, original_starts_at: 1.hour.from_now, original_ends_at: 2.hours.from_now)
      end

      it "returns both expired and current events" do
        results = finder.search(current_user)
        expect(results).to include(expired_event)
        expect(results).to include(current_event)
      end
    end

    describe "event edited to earlier date" do
      it "returns the event when querying its new date range after multiple edits" do
        freeze_time DateTime.parse("2025-12-05 12:00")

        event =
          Fabricate(
            :event,
            original_starts_at: Time.parse("2025-12-05 15:30"),
            original_ends_at: Time.parse("2025-12-05 16:30"),
          )

        expect(event.event_dates.count).to eq(1)
        expect(event.event_dates.first.finished_at).to be_nil

        event.update!(
          original_starts_at: Time.parse("2025-11-05 15:30"),
          original_ends_at: Time.parse("2025-11-05 16:30"),
        )

        expect(event.event_dates.count).to eq(2)

        event.update!(
          original_starts_at: Time.parse("2025-10-05 15:30"),
          original_ends_at: Time.parse("2025-10-05 16:30"),
        )

        expect(event.event_dates.count).to eq(3)

        october_results =
          finder.search(
            current_user,
            {
              after: Time.parse("2025-09-29 00:00:00").to_s,
              before: Time.parse("2025-11-10 00:00:00").to_s,
            },
          )

        expect(october_results).to include(event)
      end
    end

    describe "with an order parameter provided" do
      let!(:event1) { Fabricate(:event, original_starts_at: 3.days.from_now) }
      let!(:event2) { Fabricate(:event, original_starts_at: 1.day.from_now) }
      let!(:event3) { Fabricate(:event, original_starts_at: 2.days.from_now) }

      it "returns events in ascending order by default" do
        results = finder.search(current_user)
        expect(results.pluck(:id)).to eq([event2.id, event3.id, event1.id])
      end

      it "returns events in ascending order when order=asc" do
        results = finder.search(current_user, { order: "asc" })
        expect(results.pluck(:id)).to eq([event2.id, event3.id, event1.id])
      end

      it "returns events in descending order when order=desc" do
        results = finder.search(current_user, { order: "desc" })
        expect(results.pluck(:id)).to eq([event1.id, event3.id, event2.id])
      end

      it "defaults to ascending order for invalid order values" do
        results = finder.search(current_user, { order: "invalid" })
        expect(results.pluck(:id)).to eq([event2.id, event3.id, event1.id])
      end
    end
  end

  describe "by topic id" do
    fab!(:event_one) { Fabricate(:event, status: DiscourseEvents::Events::Event.statuses[:public]) }
    fab!(:event_two) { Fabricate(:event, status: DiscourseEvents::Events::Event.statuses[:public]) }

    it "returns only the event in the given topic" do
      expect(finder.search(current_user, { topic_id: event_one.post.topic_id })).to match_array(
        [event_one],
      )
    end

    it "returns nothing for a topic without an event" do
      expect(finder.search(current_user, { topic_id: Fabricate(:topic).id })).to be_empty
    end

    context "with a closed event" do
      fab!(:closed_event) do
        Fabricate(:event, status: DiscourseEvents::Events::Event.statuses[:public], closed: true)
      end

      it "excludes the closed event by default" do
        expect(finder.search(current_user, { topic_id: closed_event.post.topic_id })).to be_empty
      end

      it "includes the closed event when include_closed is set" do
        expect(
          finder.search(
            current_user,
            { topic_id: closed_event.post.topic_id, include_closed: true },
          ),
        ).to match_array([closed_event])
      end
    end
  end

  describe "by no_tags" do
    before { SiteSetting.tagging_enabled = true }

    it "includes events carrying only hidden tags" do
      hidden_tag = Fabricate(:tag, name: "event-hidden-tag")
      visible_tag = Fabricate(:tag, name: "event-visible-tag")
      Fabricate(
        :tag_group,
        permissions: {
          "staff" => TagGroupPermission.permission_types[:full],
        },
        tags: [hidden_tag],
      )
      hidden_event =
        Fabricate(:event, post: Fabricate(:post, topic: Fabricate(:topic, tags: [hidden_tag])))
      Fabricate(:event, post: Fabricate(:post, topic: Fabricate(:topic, tags: [visible_tag])))

      results = finder.search(current_user, { no_tags: true })

      expect(results).to contain_exactly(hidden_event)
    end
  end
end
