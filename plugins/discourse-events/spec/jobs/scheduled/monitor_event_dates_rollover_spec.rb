# frozen_string_literal: true

describe Jobs::DiscourseCalendar::MonitorEventDates do
  subject(:job) { described_class.new }

  describe "#finish" do
    context "when recurring topic mode is create_next_topic" do
      fab!(:event_author) { Fabricate(:user, admin: true, refresh_auto_groups: true) }
      fab!(:event_category, :category)
      fab!(:event_tag, :tag)
      fab!(:going_once_user, :user)
      fab!(:going_recurring_user, :user)

      before do
        SiteSetting.discourse_events_enabled = true
        SiteSetting.discourse_post_event_enabled = true
        SiteSetting.discourse_post_event_recurring_topic_mode = "create_next_topic"
      end

      it "preserves all-day RSVPs and completion after switching modes across DST" do
        freeze_time Time.utc(2026, 3, 20, 12)

        SiteSetting.discourse_post_event_recurring_topic_mode = "reuse_topic"

        title = "All-day rollover after British Summer Time"
        post = PostCreator.create!(event_author, title:, category: event_category.id, raw: <<~RAW)
            [event start="2026-03-21" all-day="true" status="public" timezone="Europe/London" recurrence="every_week"]
            All-day meeting notes.
            [/event]
          RAW

        original_topic = post.topic
        event = post.reload.event

        expect(event.original_starts_at).to eq_time(Time.utc(2026, 3, 21))
        expect(event.original_ends_at).to be_nil

        # Advance twice using the original reuse-topic behaviour.
        freeze_time Time.utc(2026, 3, 22, 12)
        job.execute({})

        freeze_time Time.utc(2026, 3, 29, 12)
        job.execute({})

        event.reload
        occurrence = event.event_dates.pending.sole

        # Midnight local time shifts to 23:00 UTC when BST begins.
        expect(occurrence.starts_at).to eq_time(Time.utc(2026, 4, 3, 23))
        expect(occurrence.ends_at).to be_present

        invitee =
          DiscourseEvents::Events::Invitee.create_attendance!(
            going_once_user.id,
            event.id,
            :interested,
          )

        invitee_before = invitee.attributes.slice("status", "recurring", "notified")
        event_date_ids_before = event.event_dates.pluck(:id).sort

        SiteSetting.discourse_post_event_recurring_topic_mode = "create_next_topic"
        freeze_time(occurrence.ends_at + 1.hour)

        ended_events = nil
        expect do ended_events = DiscourseEvent.track_events { job.execute({}) } end.to change(
          Topic,
          :count,
        ).by(1)

        archived_event = event.reload
        archived_post = post.reload

        expect(archived_event.recurrence).to eq("every_week")
        expect(archived_event.recurrence_until).to eq_time(occurrence.starts_at)
        expect(archived_event).to be_expired
        expect(archived_event.original_ends_at).to be_nil
        expect(archived_post.raw).to include('start="2026-03-21"')
        expect(archived_post.raw).to include("recurrence-until=")

        # The archived BBCode reparses to midnight UTC. Persisted Event
        # attributes must match, or SyncFromPost can reschedule the Event.
        expect(archived_event.original_starts_at).to eq_time(Time.utc(2026, 3, 21))
        expect(archived_event.starts_at).to eq_time(occurrence.starts_at)

        # No replacement EventDate or RSVP reset is permitted.
        expect(archived_event.event_dates.pluck(:id).sort).to eq(event_date_ids_before)
        expect(archived_event.event_dates.pending).to be_empty
        expect(occurrence.reload.finished_at).to eq_time(Time.current)
        expect(invitee.reload.attributes.slice("status", "recurring", "notified")).to eq(
          invitee_before,
        )

        first_endings =
          ended_events.count do |entry|
            entry[:event_name] == :discourse_post_event_event_ended &&
              entry[:params].first.id == archived_event.id
          end
        expect(first_endings).to eq(1)

        successor = Topic.where(title:).where.not(id: original_topic.id).sole
        expect(successor.first_post.reload.event).to be_present

        repeated_events = nil
        expect do
          repeated_events = DiscourseEvent.track_events { job.execute({}) }
        end.not_to change(Topic, :count)

        repeated_endings =
          repeated_events.count do |entry|
            entry[:event_name] == :discourse_post_event_event_ended &&
              entry[:params].first.id == archived_event.id
          end
        expect(repeated_endings).to eq(0)
        expect(archived_event.event_dates.pluck(:id).sort).to eq(event_date_ids_before)
      end

      it "preserves explicit-end all-day duration across repeated DST rollovers" do
        freeze_time Time.utc(2026, 3, 20, 12)

        title = "Weekly all-day duration across BST"

        post = PostCreator.create!(event_author, title:, category: event_category.id, raw: <<~RAW)
            [event start="2026-03-21" end="2026-03-21" all-day="true" status="public" timezone="Europe/London" recurrence="every_week"]
            One-day planning meeting.
            [/event]
          RAW

        initial_event = post.reload.event

        expect(initial_event.original_starts_at).to eq_time(Time.utc(2026, 3, 21))
        expect(initial_event.original_ends_at).to eq_time(Time.utc(2026, 3, 21).end_of_day)

        observed_ranges = []

        [
          Time.utc(2026, 3, 22, 12),
          Time.utc(2026, 3, 29, 12),
          Time.utc(2026, 4, 5, 12),
        ].each do |monitor_time|
          freeze_time monitor_time

          expect { job.execute({}) }.to change(Topic, :count).by(1)

          successor = Topic.where(title:).sole
          successor_event = successor.first_post.reload.event.reload

          expect(successor_event.all_day).to eq(true)
          expect(successor_event.recurrence).to eq("every_week")
          expect(successor_event.original_ends_at).to be_present

          observed_ranges << [
            successor_event.original_starts_at.utc.to_date.iso8601,
            successor_event.original_ends_at.utc.to_date.iso8601,
          ]
        end

        expect(observed_ranges).to eq(
          [%w[2026-03-28 2026-03-28], %w[2026-04-04 2026-04-04], %w[2026-04-11 2026-04-11]],
        )
      end

      it "preserves all-day dates without timezone drift" do
        starts_on = 7.days.after.to_date
        title = "Weekly all-day planning meeting"

        post = PostCreator.create!(event_author, title:, category: event_category.id, raw: <<~RAW)
              [event start="#{starts_on}" end="#{starts_on}" all-day="true" status="public" timezone="America/Los_Angeles" recurrence="every_week"]
              All-day meeting notes.
              [/event]
            RAW

        original_topic = post.topic
        original_event = post.reload.event
        original_date = original_event.event_dates.pending.first

        freeze_time(original_date.ends_at + 1.hour)

        expect { job.execute({}) }.to change(Topic, :count).by(1)

        original_topic.reload
        original_event.reload

        expect(original_topic.title).to eq("#{title} (archived event on #{starts_on})")
        expect(original_event.original_starts_at).to eq_time(starts_on.to_time(:utc))
        expect(original_event.recurrence).to be_blank

        successor_topic = Topic.where(title:).where.not(id: original_topic.id).sole
        successor_event = successor_topic.first_post.event

        expect(successor_event.all_day).to eq(true)
        expect(successor_event.original_starts_at.to_date).to eq(starts_on + 7.days)
        expect(successor_topic.first_post.raw).to include("start=#{starts_on + 7.days}")
      end

      it "ignores a long malformed event tag before a valid recurring event" do
        starts_at = 7.days.after.change(sec: 0)
        ends_at = starts_at + 1.hour
        title = "Weekly meeting after malformed event example"
        fence = "`" * 3
        malformed_tag = "[event #{"a " * 5_000}\\\" ]"

        post = PostCreator.create!(event_author, title:, category: event_category.id, raw: <<~RAW)
              Example of malformed Event markup:

              #{fence}
              #{malformed_tag}
              #{fence}

              [event start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week"]
              Actual recurring meeting.
              [/event]
            RAW

        original_topic_id = post.topic_id

        freeze_time(ends_at + 1.hour)

        expect { job.execute({}) }.to change(Topic, :count).by(1)

        successor_topic = Topic.where(title:).where.not(id: original_topic_id).sole
        successor_post = successor_topic.first_post

        expect(successor_post.raw).to include(malformed_tag)
        expect(successor_post.event).to be_present
        expect(successor_post.event.original_starts_at).to eq_time(starts_at + 7.days)
      end

      it "rolls over an event with an unmatched guillemet in an unquoted attribute" do
        starts_at = 7.days.after.change(sec: 0)
        ends_at = starts_at + 1.hour
        title = "Weekly meeting with unquoted guillemet"

        post = PostCreator.create!(event_author, title:, category: event_category.id, raw: <<~RAW)
              [event location=«room start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week"]
              Meeting notes.
              [/event]
            RAW

        original_topic_id = post.topic_id
        original_event = post.reload.event

        expect(original_event).to be_present
        expect(original_event.location).to eq("«room")

        freeze_time(ends_at + 1.hour)

        expect { job.execute({}) }.to change(Topic, :count).by(1)

        successor_topic = Topic.where(title:).where.not(id: original_topic_id).sole
        successor_post = successor_topic.first_post

        expect(successor_post.raw).to include("location=«room")
        expect(successor_post.event.location).to eq("«room")
        expect(successor_post.event.original_starts_at).to eq_time(starts_at + 7.days)
      end

      it "rolls over an event with an apostrophe in an unquoted attribute" do
        starts_at = 7.days.after.change(sec: 0)
        ends_at = starts_at + 1.hour
        title = "Weekly meeting with unquoted apostrophe"

        post = PostCreator.create!(event_author, title:, category: event_category.id, raw: <<~RAW)
              [event name=John's start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week"]
              Meeting notes.
              [/event]
            RAW

        original_topic_id = post.topic_id
        expect(post.reload.event).to be_present

        freeze_time(ends_at + 1.hour)

        expect { job.execute({}) }.to change(Topic, :count).by(1)

        successor_topic = Topic.where(title:).where.not(id: original_topic_id).sole
        successor_post = successor_topic.first_post

        expect(successor_post.raw).to include("name=John's")
        expect(successor_post.event.original_starts_at).to eq_time(starts_at + 7.days)
        expect(post.reload.event.recurrence).to be_blank
      end

      it "rolls over adjacent BBCode attributes following a quoted value" do
        starts_at = 7.days.after.change(sec: 0)
        ends_at = starts_at + 1.hour
        title = "Recurring event with adjacent attributes"

        post = PostCreator.create!(event_author, title:, category: event_category.id, raw: <<~RAW)
              [event name='Johnny's start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}"end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week"]
              Meeting notes.
              [/event]
            RAW

        original_topic_id = post.topic_id
        event = post.reload.event

        expect(event).to be_present
        expect(event.original_ends_at).to eq_time(ends_at)

        event_date = event.event_dates.pending.first
        freeze_time(ends_at + 1.hour)

        expect { job.execute({}) }.to change(Topic, :count).by(1)

        successor_topic = Topic.where(title:).where.not(id: original_topic_id).sole
        successor_post = successor_topic.first_post

        expect(successor_post.raw).to include("name='Johnny's")
        expect(successor_post.event).to be_present
        expect(successor_post.event.original_starts_at).to eq_time(starts_at + 7.days)
        expect(event_date.reload.finished_at).to be_present
      end

      it "keeps the Event tag valid when removing a glued start attribute" do
        starts_at = 7.days.after.change(sec: 0)
        ends_at = starts_at + 1.hour
        title = "Recurring event with adjacent bare attribute"

        post = PostCreator.create!(event_author, title:, category: event_category.id, raw: <<~RAW)
              [event start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}"s end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week"]
              Meeting notes.
              [/event]
            RAW

        original_topic_id = post.topic_id
        event = post.reload.event

        expect(event).to be_present

        event_date = event.event_dates.pending.first
        freeze_time(ends_at + 1.hour)

        expect { job.execute({}) }.to change(Topic, :count).by(1)

        successor_topic = Topic.where(title:).where.not(id: original_topic_id).sole
        successor_post = successor_topic.first_post

        expect(post.reload.raw).to include("[event s ")
        expect(successor_post.raw).to include("[event s ")
        expect(successor_post.event).to be_present
        expect(successor_post.event.original_starts_at).to eq_time(starts_at + 7.days)
        expect(event_date.reload.finished_at).to be_present
      end

      it "ignores a code-block decoy before an event with an unquoted apostrophe" do
        starts_at = 7.days.after.change(sec: 0)
        ends_at = starts_at + 1.hour
        title = "Weekly meeting with apostrophe and code example"
        fence = "`" * 3

        post = PostCreator.create!(event_author, title:, category: event_category.id, raw: <<~RAW)
              Example of event markup:

              #{fence}
              [event start="2000-01-01 10:00" recurrence="every_week"]
              [/event]
              #{fence}

              [event name=John's start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week"]
              Actual meeting notes.
              [/event]
            RAW

        original_topic_id = post.topic_id
        expect(post.reload.event).to be_present

        freeze_time(ends_at + 1.hour)

        expect { job.execute({}) }.to change(Topic, :count).by(1)

        successor_topic = Topic.where(title:).where.not(id: original_topic_id).sole
        successor_post = successor_topic.first_post

        expect(successor_post.raw).to include(
          %[event start="2000-01-01 10:00" recurrence="every_week"],
        )
        expect(successor_post.raw).to include("name=John's")
        expect(successor_post.event.original_starts_at).to eq_time(starts_at + 7.days)
        expect(post.reload.event.recurrence).to be_blank
      end

      it "ignores event markup in code blocks when creating a successor" do
        starts_at = 7.days.after.change(sec: 0)
        ends_at = starts_at + 1.hour
        title = "Weekly planning with event example"
        fence = "`" * 3

        post = PostCreator.create!(event_author, title:, category: event_category.id, raw: <<~RAW)
              Example Event markup:

              #{fence}
              [event start="2000-01-01 10:00" recurrence="every_week"]
              [/event]
              #{fence}

              [event start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week"]
              Actual meeting notes.
              [/event]
            RAW

        original_topic = post.topic
        original_event = post.reload.event
        original_date = original_event.event_dates.pending.first

        freeze_time(ends_at + 1.hour)

        expect { job.execute({}) }.to change(Topic, :count).by(1)

        original_topic.reload
        original_event.reload
        post.reload

        expect(post.raw).to include(%[event start="2000-01-01 10:00" recurrence="every_week"])
        expect(original_event.recurrence).to be_blank

        successor_topic = Topic.where(title:).where.not(id: original_topic.id).sole
        successor_post = successor_topic.first_post
        successor_event = successor_post.event

        expect(successor_post.raw).to include(
          %[event start="2000-01-01 10:00" recurrence="every_week"],
        )
        expect(successor_event.original_starts_at).to eq_time(original_date.starts_at + 7.days)
      end

      it "disambiguates archived titles that collide after truncation" do
        starts_at = 7.days.after.change(sec: 0)
        ends_at = starts_at + 1.hour

        prefix =
          ("Weekly planning meeting discussion notes agenda " * 10)[
            0,
            SiteSetting.max_topic_title_length - 1
          ]
        first_title = "#{prefix}A"
        second_title = "#{prefix}B"

        first_post =
          PostCreator.create!(
            event_author,
            title: first_title,
            category: event_category.id,
            raw: <<~RAW,
              [event start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week"]
              First meeting.
              [/event]
            RAW
          )

        second_post =
          PostCreator.create!(
            event_author,
            title: second_title,
            category: event_category.id,
            raw: <<~RAW,
              [event start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week"]
              Second meeting.
              [/event]
            RAW
          )

        first_topic = first_post.topic
        second_topic = second_post.topic

        freeze_time(ends_at + 1.hour)

        expect { job.execute({}) }.to change(Topic, :count).by(2)

        first_topic.reload
        second_topic.reload

        expect(first_topic.title).not_to eq(second_topic.title)
        expect(first_topic.title).to end_with(
          "(archived event on #{starts_at.utc.strftime("%Y-%m-%d")})",
        )
        expect(second_topic.title).to include(starts_at.utc.strftime("%Y-%m-%d"))
        expect(first_topic.title.length).to be <= SiteSetting.max_topic_title_length
        expect(second_topic.title.length).to be <= SiteSetting.max_topic_title_length

        expect(Topic.where(title: first_title).where.not(id: first_topic.id)).to exist
        expect(Topic.where(title: second_title).where.not(id: second_topic.id)).to exist
      end

      it "creates a successor when the maximum topic title length is shorter than the archive suffix" do
        SiteSetting.min_topic_title_length = 1
        SiteSetting.max_topic_title_length = 5

        starts_at = 7.days.after.change(sec: 0)
        ends_at = starts_at + 1.hour
        title = "Meet"

        post = PostCreator.create!(event_author, title:, category: event_category.id, raw: <<~RAW)
              [event start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week"]
              Meeting notes.
              [/event]
            RAW

        original_topic = post.topic

        freeze_time(ends_at + 1.hour)

        expect { job.execute({}) }.to change(Topic, :count).by(1)

        original_topic.reload

        expect(original_topic.title.length).to be <= SiteSetting.max_topic_title_length
        expect(Topic.where(title:).where.not(id: original_topic.id)).to exist
      end

      it "retries a failed archival revision only for a duplicate archived title" do
        SiteSetting.duplicate_topic_titles = "disallowed"
        starts_at = 7.days.after.change(sec: 0)
        ends_at = starts_at + 1.hour
        title = "Weekly planning title retry"
        date = starts_at.utc.strftime("%Y-%m-%d")
        first_archive_title = "#{title} (archived event on #{date})"

        post = PostCreator.create!(event_author, title:, category: event_category.id, raw: <<~RAW)
              [event start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week"]
              Meeting notes.
              [/event]
            RAW
        original_topic = post.topic
        Fabricate(:topic, title: first_archive_title, category: event_category, user: event_author)

        attempted_titles = []
        allow_any_instance_of(PostRevisor).to receive(:revise!).and_wrap_original do |method, *args|
          attempted_titles << args.fetch(1).fetch(:title)
          method.call(*args)
        end

        freeze_time(ends_at + 1.hour)

        expect { job.execute({}) }.to change(Topic, :count).by(1)
        expect(attempted_titles).to eq(
          [first_archive_title, "#{first_archive_title} ##{original_topic.id}"],
        )
        expect(original_topic.reload.title).to eq("#{first_archive_title} ##{original_topic.id}")
        expect(Topic.where(title:).where.not(id: original_topic.id)).to exist
      end

      it "allows an archived title matching a topic hidden from its author" do
        SiteSetting.duplicate_topic_titles = "disallowed"
        original_author = Fabricate(:user, refresh_auto_groups: true)
        SiteSetting.discourse_post_event_allowed_on_groups = Group::AUTO_GROUPS[:trust_level_0].to_s

        starts_at = 7.days.after.change(sec: 0)
        ends_at = starts_at + 1.hour
        title = "Weekly planning with hidden collision"

        post =
          PostCreator.create!(original_author, title:, category: event_category.id, raw: <<~RAW)
              [event start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week"]
              Meeting notes.
              [/event]
            RAW

        original_topic = post.topic
        archive_title = "#{title} (archived event on #{starts_at.utc.strftime("%Y-%m-%d")})"

        private_group = Fabricate(:group)
        hidden_category =
          Fabricate(:category).tap do |category|
            category.set_permissions(private_group => :full)
            category.save!
          end

        Fabricate(:topic, title: archive_title, category: hidden_category, user: event_author)

        expect(original_author.guardian.can_see_category?(hidden_category)).to eq(false)

        freeze_time(ends_at + 1.hour)

        expect { job.execute({}) }.to change(Topic, :count).by(1)

        original_topic.reload

        expect(original_topic.title).to eq(archive_title)
        expect(Topic.where(title: archive_title).count).to eq(2)
        expect(Topic.where(title:).where.not(id: original_topic.id)).to exist
      end

      shared_examples "ineligible recurring author" do |status, changes|
        it "does not publish a successor for a #{status} event author" do
          author = Fabricate(:user, refresh_auto_groups: true)
          SiteSetting.discourse_post_event_allowed_on_groups =
            Group::AUTO_GROUPS[:trust_level_0].to_s

          starts_at = 7.days.after.change(sec: 0)
          ends_at = starts_at + 1.hour
          title = "Recurring event by subsequently #{status} author"

          post = PostCreator.create!(author, title:, category: event_category.id, raw: <<~RAW)
                [event start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week"]
                Meeting notes.
                [/event]
              RAW

          event_date = post.reload.event.event_dates.pending.first
          original_raw = post.raw
          author.update_columns(**changes)

          expect(author.reload.active?).to eq(false) if changes.key?(:active)
          expect(author.reload.staged?).to eq(true) if changes.key?(:staged)

          freeze_time(ends_at + 1.hour)

          expect { job.execute({}) }.not_to change(Topic, :count)
          expect(event_date.reload.finished_at).to be_nil
          expect(post.reload.raw).to eq(original_raw)

          expect(
            DiscourseEvents::Events::Event::CreateSuccessorTopic.call(
              params: {
                event_date_id: event_date.id,
              },
            ),
          ).to fail_a_policy(:rollover_allowed)
        end
      end

      include_examples "ineligible recurring author", "deactivated", { active: false }
      include_examples "ineligible recurring author", "staged", { staged: true }

      it "keeps a renamed host linked to the archived and successor Events" do
        host = Fabricate(:user, refresh_auto_groups: true)
        starts_at = 7.days.after.change(sec: 0)
        ends_at = starts_at + 1.hour
        title = "Recurring Event whose host was renamed"
        old_username = host.username

        post = PostCreator.create!(event_author, title:, category: event_category.id, raw: <<~RAW)
              [event start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week" hosts="#{old_username}"]
              Meeting notes.
              [/event]
            RAW

        occurrence = post.reload.event.event_dates.pending.first
        expect(post.event.hosts.map(&:id)).to eq([host.id])

        new_username = "renamedhost#{host.id}"
        host.update_columns(username: new_username, username_lower: new_username.downcase)
        expect(User.find_by(username_lower: old_username.downcase)).to be_nil

        freeze_time(ends_at + 1.hour)
        expect { job.execute({}) }.to change(Topic, :count).by(1)

        archived = post.reload
        expect(archived.raw).to include("hosts=#{new_username}")
        expect(archived.raw).not_to include(old_username)
        expect(archived.raw).to include("Meeting notes.")
        expect(archived.event.reload.hosts.map(&:id)).to eq([host.id])
        expect(archived.event.recurrence).to be_nil
        expect(occurrence.reload.finished_at).to be_present

        successor = Topic.where(title:).where.not(id: post.topic_id).sole.first_post.reload
        expect(successor.event.hosts.map(&:id)).to eq([host.id])
        expect(successor.event.recurrence).to eq("every_week")
      end

      it "removes unresolvable deleted-host references without blocking archival" do
        former_host = Fabricate(:user, refresh_auto_groups: true)
        starts_at = 7.days.after.change(sec: 0)
        ends_at = starts_at + 1.hour
        title = "Recurring Event whose host was deleted"
        old_username = former_host.username

        post = PostCreator.create!(event_author, title:, category: event_category.id, raw: <<~RAW)
              [event start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week" hosts="#{old_username}"]
              Meeting notes.
              [/event]
            RAW

        occurrence = post.reload.event.event_dates.pending.first
        expect(post.event.hosts.map(&:id)).to eq([former_host.id])

        # Reproduce the relevant consequences of user deletion: the EventHost
        # association is removed, and the original username no longer resolves.
        DiscourseEvents::Events::EventHost.where(
          post_id: post.id,
          user_id: former_host.id,
        ).delete_all
        new_username = "unavailablehost#{former_host.id}"
        former_host.update_columns(username: new_username, username_lower: new_username.downcase)
        expect(User.find_by(username_lower: old_username.downcase)).to be_nil

        freeze_time(ends_at + 1.hour)
        expect { job.execute({}) }.to change(Topic, :count).by(1)

        archived = post.reload
        expect(archived.raw).not_to match(/\shosts=/)
        expect(archived.raw).to include("Meeting notes.")
        expect(archived.event.reload.hosts).to be_empty
        expect(archived.event.recurrence).to be_nil
        expect(occurrence.reload.finished_at).to be_present

        successor = Topic.where(title:).where.not(id: post.topic_id).sole.first_post.reload
        expect(successor.event.hosts).to be_empty
        expect(successor.event.recurrence).to eq("every_week")
      end

      it "omits a subsequently suspended host from the successor but preserves the archived hosts" do
        continuing_host = Fabricate(:user, refresh_auto_groups: true)
        suspended_host = Fabricate(:user, refresh_auto_groups: true)
        starts_at = 7.days.after.change(sec: 0)
        ends_at = starts_at + 1.hour
        title = "Recurring event with an inherited suspended host"

        post = PostCreator.create!(event_author, title:, category: event_category.id, raw: <<~RAW)
              [event start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week" hosts="#{continuing_host.username},#{suspended_host.username}"]
              Meeting notes.
              [/event]
            RAW

        event = post.reload.event
        event_date = event.event_dates.pending.first
        expect(event.hosts.map(&:id)).to contain_exactly(continuing_host.id, suspended_host.id)

        suspended_host.update_columns(suspended_till: 1.year.from_now)
        expect(suspended_host.reload.suspended?).to eq(true)

        freeze_time(ends_at + 1.hour)

        expect { job.execute({}) }.to change(Topic, :count).by(1)

        archived = post.reload
        expect(archived.event.reload.recurrence).to be_nil
        expect(archived.event.hosts.map(&:id)).to contain_exactly(
          continuing_host.id,
          suspended_host.id,
        )
        expect(archived.raw).to include(suspended_host.username)
        expect(event_date.reload.finished_at).to be_present

        successor_topic = Topic.where(title:).where.not(id: post.topic_id).sole
        successor_post = successor_topic.first_post.reload
        expect(successor_post.event.hosts.map(&:id)).to eq([continuing_host.id])
        expect(successor_post.raw).to include(continuing_host.username)
        expect(successor_post.raw).not_to include(suspended_host.username)
        expect(successor_post.event.recurrence).to eq("every_week")
      end

      it "removes the successor hosts attribute when no inherited host remains eligible" do
        suspended_host = Fabricate(:user, refresh_auto_groups: true)
        starts_at = 7.days.after.change(sec: 0)
        ends_at = starts_at + 1.hour
        title = "Recurring event with no eligible remaining hosts"

        post = PostCreator.create!(event_author, title:, category: event_category.id, raw: <<~RAW)
              [event start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week" hosts="#{suspended_host.username}"]
              Meeting notes.
              [/event]
            RAW

        event_date = post.reload.event.event_dates.pending.first
        suspended_host.update_columns(suspended_till: 1.year.from_now)
        freeze_time(ends_at + 1.hour)

        expect { job.execute({}) }.to change(Topic, :count).by(1)

        expect(post.reload.event.hosts.map(&:id)).to eq([suspended_host.id])
        expect(event_date.reload.finished_at).to be_present

        successor_topic = Topic.where(title:).where.not(id: post.topic_id).sole
        successor_post = successor_topic.first_post.reload
        expect(successor_post.event.hosts).to be_empty
        expect(successor_post.raw).not_to match(/\shosts=/)
        expect(successor_post.event.recurrence).to eq("every_week")
      end

      it "does not publish a successor for a silenced event author" do
        author = Fabricate(:user, refresh_auto_groups: true)
        SiteSetting.discourse_post_event_allowed_on_groups = Group::AUTO_GROUPS[:trust_level_0].to_s

        starts_at = 7.days.after.change(sec: 0)
        ends_at = starts_at + 1.hour
        title = "Recurring event by subsequently silenced author"

        post = PostCreator.create!(author, title:, category: event_category.id, raw: <<~RAW)
              [event start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week"]
              Meeting notes.
              [/event]
            RAW

        original_topic = post.topic
        event_date = post.reload.event.event_dates.pending.first

        expect(original_topic.visible).to eq(true)

        expect(UserSilencer.silence(author, nil, keep_posts: true)).to eq(true)

        expect(author.reload.silenced?).to eq(true)
        expect(post.reload.hidden?).to eq(false)
        expect(original_topic.reload.visible).to eq(true)

        freeze_time(ends_at + 1.hour)

        expect { job.execute({}) }.not_to change(Topic, :count)

        expect(Topic.where(title:).where.not(id: original_topic.id)).not_to exist
        expect(author.reload.silenced?).to eq(true)
        expect(post.reload.hidden?).to eq(false)
        expect(event_date.reload.finished_at).to be_nil
        expect(post.reload.event.recurrence).to eq("every_week")

        expect(
          DiscourseEvents::Events::Event::CreateSuccessorTopic.call(
            params: {
              event_date_id: event_date.id,
            },
          ),
        ).to fail_a_policy(:rollover_allowed)

        expect(event_date.reload.finished_at).to be_nil

        UserSilencer.unsilence(author)
        expect(author.reload.silenced?).to eq(false)

        expect { job.execute({}) }.to change(Topic, :count).by(1)

        successor_topic = Topic.where(title:).where.not(id: original_topic.id).sole

        expect(successor_topic.first_post.user_id).to eq(author.id)
        expect(successor_topic.first_post.event).to be_present
        expect(event_date.reload.finished_at).to be_present

        expect { job.execute({}) }.not_to change(Topic, :count)
      end

      shared_examples "moderated recurring source" do |description, restriction|
        it "defers successor creation while the source #{description}" do
          starts_at = 7.days.after.change(sec: 0)
          ends_at = starts_at + 1.hour
          title = "Moderated recurring meeting #{restriction}"

          post = PostCreator.create!(event_author, title:, category: event_category.id, raw: <<~RAW)
                [event start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week"]
                Meeting notes.
                [/event]
              RAW

          original_topic = post.topic
          original_event = post.reload.event
          event_date = original_event.event_dates.pending.first

          case restriction
          when :post
            post.update_columns(hidden: true, hidden_at: Time.current)
          when :topic
            original_topic.update_columns(visible: false)
          end

          freeze_time(ends_at + 1.hour)

          expect { job.execute({}) }.not_to change(Topic, :count)

          expect(event_date.reload.finished_at).to be_nil
          expect(original_event.reload.recurrence).to eq("every_week")
          expect(Topic.where(title:).where.not(id: original_topic.id)).not_to exist

          case restriction
          when :post
            post.update_columns(hidden: false, hidden_at: nil)
          when :topic
            original_topic.update_columns(visible: true)
          end

          expect { job.execute({}) }.to change(Topic, :count).by(1)

          successor_topic = Topic.where(title:).where.not(id: original_topic.id).sole

          expect(successor_topic.first_post.event).to be_present
          expect(event_date.reload.finished_at).to be_present

          expect { job.execute({}) }.not_to change(Topic, :count)
        end
      end

      include_examples "moderated recurring source", "post is hidden", :post
      include_examples "moderated recurring source", "topic is non-visible", :topic

      it "creates a successor when the original author loses event creation permission" do
        restricted_author = Fabricate(:user, refresh_auto_groups: true)

        SiteSetting.discourse_post_event_allowed_on_groups = Group::AUTO_GROUPS[:trust_level_0].to_s

        starts_at = 7.days.after.change(sec: 0)
        ends_at = starts_at + 1.hour
        title = "Weekly meeting after event permission change"

        post =
          PostCreator.create!(restricted_author, title:, category: event_category.id, raw: <<~RAW)
              [event start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week"]
              Meeting notes.
              [/event]
            RAW

        original_topic_id = post.topic_id
        original_event = post.reload.event
        original_date = original_event.event_dates.pending.first

        expect(original_event.recurrence).to eq("every_week")

        SiteSetting.discourse_post_event_allowed_on_groups = Group::AUTO_GROUPS[:staff].to_s

        expect(Guardian.new(restricted_author).can_create_discourse_post_event?).to eq(false)

        expect(Discourse.system_user.guardian.can_create_discourse_post_event?).to eq(true)

        freeze_time(ends_at + 1.hour)

        expect { job.execute({}) }.to change(Topic, :count).by(1)

        successor_topic = Topic.where(title:).where.not(id: original_topic_id).sole

        successor_post = successor_topic.first_post
        successor_event = successor_post.reload.event

        expect(successor_topic.user_id).to eq(restricted_author.id)
        expect(successor_post.user_id).to eq(restricted_author.id)
        expect(successor_event).to be_present
        expect(successor_event.recurrence).to eq("every_week")
        expect(successor_event.original_starts_at).to eq_time(starts_at + 7.days)

        expect(original_date.reload.finished_at).to be_present
        expect(original_event.reload.recurrence).to be_nil
      end

      it "continues an established recurrence after the original author loses topic-create permission" do
        restricted_author = Fabricate(:user, refresh_auto_groups: true)
        SiteSetting.discourse_post_event_allowed_on_groups = Group::AUTO_GROUPS[:trust_level_0].to_s

        starts_at = 7.days.after.change(sec: 0)
        ends_at = starts_at + 1.hour
        title = "Weekly planning after permission change"

        post =
          PostCreator.create!(restricted_author, title:, category: event_category.id, raw: <<~RAW)
              [event start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week"]
              Meeting notes.
              [/event]
            RAW

        original_topic = post.topic

        event_category.set_permissions(everyone: :readonly, staff: :full)
        event_category.save!

        expect(restricted_author.guardian.can_create_topic_on_category?(event_category)).to eq(
          false,
        )

        freeze_time(ends_at + 1.hour)

        expect { job.execute({}) }.to change(Topic, :count).by(1)

        original_topic.reload

        successor_topic = Topic.where(title:).where.not(id: original_topic.id).sole

        expect(successor_topic.user_id).to eq(restricted_author.id)
        expect(successor_topic.first_post.user_id).to eq(restricted_author.id)
        expect(successor_topic.category_id).to eq(event_category.id)
      end

      it "continues processing later events after a successor creation failure" do
        starts_at = 7.days.after.change(sec: 0)
        ends_at = starts_at + 1.hour

        create_post =
          lambda do |title|
            PostCreator.create!(event_author, title:, category: event_category.id, raw: <<~RAW)
              [event start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week"]
              Meeting notes.
              [/event]
            RAW
          end

        failing_post = create_post.call("Failing weekly planning")
        successful_post = create_post.call("Successful weekly planning")

        failing_date = failing_post.reload.event.event_dates.pending.first
        successful_date = successful_post.reload.event.event_dates.pending.first

        expect(failing_date.id).to be < successful_date.id

        freeze_time(ends_at + 1.hour)

        allow(DiscourseEvents::Events::Event::CreateSuccessorTopic).to receive(
          :call,
        ).and_wrap_original do |original, request|
          if request.fetch(:params).fetch(:event_date_id) == failing_date.id
            raise StandardError, "simulated successor creation failure"
          end

          original.call(**request)
        end

        expect { job.execute({}) }.to change(Topic, :count).by(1)

        expect(failing_date.reload.finished_at).to be_nil
        expect(DiscourseEvents::Events::EventDate.pending.where(id: failing_date.id)).to exist

        expect(successful_date.reload.finished_at).to be_present

        successor_topic =
          Topic
            .where(title: "Successful weekly planning")
            .where.not(id: successful_post.topic_id)
            .sole

        successor_event = successor_topic.first_post.reload.event

        expect(successor_event.original_starts_at).to eq_time(starts_at + 7.days)
      end

      it "rolls back archival when creating the successor post fails" do
        starts_at = 7.days.after.change(sec: 0)
        ends_at = starts_at + 1.hour
        title = "Weekly planning rollback"

        post = PostCreator.create!(event_author, title:, category: event_category.id, raw: <<~RAW)
              [event start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week"]
              Meeting notes.
              [/event]
            RAW

        original_raw = post.raw
        event = post.reload.event
        event_date = event.event_dates.pending.first

        invitee =
          DiscourseEvents::Events::Invitee.create_attendance!(
            going_once_user.id,
            event.id,
            :interested,
          )

        freeze_time(ends_at + 1.hour)

        allow(PostCreator).to receive(:create!).and_raise(
          StandardError,
          "simulated successor post failure",
        )
        allow(Discourse).to receive(:warn_exception)

        expect { job.execute({}) }.not_to change(Topic, :count)

        expect(Discourse).to have_received(:warn_exception).with(
          an_instance_of(StandardError),
          message: "Failed to process Discourse event date #{event_date.id}",
        )

        expect(post.reload.raw).to eq(original_raw)
        expect(post.topic.reload.title).to eq(title)
        expect(event.reload.recurrence).to eq("every_week")
        expect(event.original_starts_at).to eq_time(starts_at)
        expect(event_date.reload.finished_at).to be_nil
        expect(invitee.reload.status).to eq(DiscourseEvents::Events::Invitee.statuses[:interested])

        # A subsequent monitoring run must be able to complete the rollover.
        allow(PostCreator).to receive(:create!).and_call_original

        expect { job.execute({}) }.to change(Topic, :count).by(1)

        expect(event_date.reload.finished_at).to eq_time(Time.current)
        expect(event.reload.recurrence).to be_nil

        successor_topic = Topic.where(title:).where.not(id: post.topic_id).sole
        expect(successor_topic.first_post.reload.event.recurrence).to eq("every_week")
      end

      it "keeps the occurrence pending when successor creation fails" do
        starts_at = 7.days.after.change(sec: 0)
        ends_at = starts_at + 1.hour

        post =
          PostCreator.create!(
            event_author,
            title: "Weekly planning retry",
            category: event_category.id,
            raw: <<~RAW,
              [event start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week"]
              Meeting notes.
              [/event]
            RAW
          )

        event_date = post.reload.event.event_dates.pending.first

        freeze_time(ends_at + 1.hour)

        DiscourseEvents::Events::Event::CreateSuccessorTopic.stubs(:call).raises(
          StandardError,
          "successor creation failed",
        )

        allow(Discourse).to receive(:warn_exception)

        expect { job.execute({}) }.not_to change(Topic, :count)

        expect(Discourse).to have_received(:warn_exception).with(
          an_instance_of(StandardError),
          message: "Failed to process Discourse event date #{event_date.id}",
        )

        expect(event_date.reload.finished_at).to be_nil
        expect(DiscourseEvents::Events::EventDate.pending.where(id: event_date.id)).to exist
      end

      it "preserves the completed topic and creates a successor for the next occurrence" do
        starts_at = 7.days.after.change(sec: 0)
        ends_at = starts_at + 1.hour
        title = "Weekly planning meeting"

        post =
          PostCreator.create!(
            event_author,
            title:,
            category: event_category.id,
            tags: [event_tag.name],
            raw: <<~RAW,
              [event start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week"]
              Meeting notes and files go here.
              [/event]
            RAW
          )

        original_topic = post.topic
        original_event = post.reload.event
        original_date = original_event.event_dates.pending.first

        DiscourseEvents::Events::Invitee.create_attendance!(
          going_once_user.id,
          original_event.id,
          :going,
        )
        DiscourseEvents::Events::Invitee.create_attendance!(
          going_recurring_user.id,
          original_event.id,
          :going,
          recurring: true,
        )

        freeze_time(ends_at + 1.hour)

        expect { job.execute({}) }.to change(Topic, :count).by(1)

        original_topic.reload
        original_event.reload

        expect(original_topic.id).to eq(post.topic_id)
        expect(original_topic.title).to eq(
          "#{title} (archived event on #{original_date.starts_at.utc.strftime("%Y-%m-%d")})",
        )
        expect(original_event.recurrence).to be_blank
        expect(original_event.event_dates.pending).to be_empty

        original_once = original_event.invitees.find_by(user_id: going_once_user.id)
        original_recurring = original_event.invitees.find_by(user_id: going_recurring_user.id)

        expect(original_once.status).to eq(DiscourseEvents::Events::Invitee.statuses[:going])
        expect(original_once.recurring).to eq(false)
        expect(original_recurring.status).to eq(DiscourseEvents::Events::Invitee.statuses[:going])
        expect(original_recurring.recurring).to eq(true)

        successor_topic = Topic.where(title:).where.not(id: original_topic.id).sole
        successor_post = successor_topic.first_post
        successor_event = successor_post.event

        expect(successor_topic.user_id).to eq(event_author.id)
        expect(successor_topic.category_id).to eq(event_category.id)
        expect(successor_topic.tags.pluck(:name)).to contain_exactly(event_tag.name)
        expect(successor_post.raw).to include("Meeting notes and files go here.")

        expect(successor_event.recurrence).to eq("every_week")
        expect(successor_event.original_starts_at).to eq_time(original_date.starts_at + 7.days)
        expect(successor_event.original_ends_at).to eq_time(original_date.ends_at + 7.days)

        expect(successor_event.invitees.find_by(user_id: going_once_user.id)).to be_nil

        successor_recurring = successor_event.invitees.find_by(user_id: going_recurring_user.id)
        expect(successor_recurring.status).to eq(DiscourseEvents::Events::Invitee.statuses[:going])
        expect(successor_recurring.recurring).to eq(true)
      end
    end
  end
end
