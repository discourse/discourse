# frozen_string_literal: true

module DiscourseEvents::Events
  describe DiscourseEvents::EventsController do
    describe "#index" do
      before do
        Jobs.run_immediately!
        SiteSetting.discourse_events_enabled = true
        SiteSetting.discourse_post_event_enabled = true
        SiteSetting.displayed_invitees_limit = 3
      end

      it "avoids N+1 queries when returning multiple events" do
        # Warmup
        get "/discourse-post-event/events.json"

        # Test with 1 event
        Fabricate(:event, original_starts_at: 1.day.from_now)
        queries_with_1_event = track_sql_queries { get "/discourse-post-event/events.json" }
        expect(response.status).to eq(200)
        expect(response.parsed_body["events"].length).to eq(1)

        # Test with 3 events
        Fabricate(:event, original_starts_at: 2.days.from_now)
        Fabricate(:event, original_starts_at: 3.days.from_now)
        queries_with_3_events = track_sql_queries { get "/discourse-post-event/events.json" }
        expect(response.status).to eq(200)
        expect(response.parsed_body["events"].length).to eq(3)

        expect(queries_with_3_events.count).to eq(queries_with_1_event.count)
      end

      shared_examples "recurring event index query count" do |topic_mode|
        it "avoids N+1 queries for recurring events in #{topic_mode} mode" do
          SiteSetting.discourse_post_event_recurring_topic_mode = topic_mode

          # Warm up route/serializer caches before measuring query counts.
          get "/discourse-post-event/events.json"

          create_recurring_event =
            lambda do |days|
              starts_at = days.days.from_now.change(sec: 0)
              event =
                Fabricate(
                  :event,
                  original_starts_at: starts_at,
                  original_ends_at: starts_at + 1.hour,
                  recurrence: "every_week",
                )

              topic = event.post.topic
              topic.custom_fields[
                DiscourseEvents::Events::Event::RECURRENCE_ANCHOR_TOPIC_CUSTOM_FIELD
              ] = (starts_at - 7.days).iso8601
              topic.save_custom_fields
            end

          create_recurring_event.call(1)
          queries_with_1_event = track_sql_queries { get "/discourse-post-event/events.json" }
          expect(response.status).to eq(200)
          expect(response.parsed_body["events"].length).to eq(1)

          create_recurring_event.call(2)
          create_recurring_event.call(3)
          queries_with_3_events = track_sql_queries { get "/discourse-post-event/events.json" }
          expect(response.status).to eq(200)
          expect(response.parsed_body["events"].length).to eq(3)
          expect(
            response.parsed_body["events"].all? do |event|
              event["recurrence_anchor_starts_at"].present?
            end,
          ).to eq(true)

          expect(queries_with_3_events.count).to eq(queries_with_1_event.count)
        end
      end

      include_examples "recurring event index query count", "reuse_topic"
      include_examples "recurring event index query count", "create_next_topic"

      it "excludes deleted events" do
        active_event1 = Fabricate(:event, original_starts_at: 1.day.from_now)
        active_event2 = Fabricate(:event, original_starts_at: 2.days.from_now)
        deleted_event =
          Fabricate(:event, original_starts_at: 3.days.from_now, deleted_at: 1.hour.ago)

        get "/discourse-post-event/events.json"

        expect(response.status).to eq(200)
        events = response.parsed_body["events"]
        event_ids = events.map { |e| e["id"] }

        expect(event_ids).to match_array([active_event1.id, active_event2.id])
      end

      it "excludes closed events" do
        active_event1 = Fabricate(:event, original_starts_at: 1.day.from_now)
        active_event2 = Fabricate(:event, original_starts_at: 2.days.from_now)
        closed_event = Fabricate(:event, original_starts_at: 3.days.from_now, closed: true)

        get "/discourse-post-event/events.json"

        expect(response.status).to eq(200)
        events = response.parsed_body["events"]
        event_ids = events.map { |e| e["id"] }

        expect(event_ids).to match_array([active_event1.id, active_event2.id])
      end

      it "includes linkified multiline description HTML in detailed JSON" do
        event =
          Fabricate(
            :event,
            original_starts_at: 1.day.from_now,
            description: "Visit https://example.com\n\nBring snacks",
          )

        get "/discourse-post-event/events.json", params: { include_details: "true" }

        expect(response.status).to eq(200)
        description_html =
          response.parsed_body["events"].find { |event_json| event_json["id"] == event.id }[
            "description_html"
          ]
        expect(description_html).to include('<a href="https://example.com"')
        expect(description_html).to include("<p>Bring snacks</p>")
      end

      it "returns card fields without cooking event text for every event" do
        creator = Fabricate(:user)
        event =
          Fabricate(
            :event,
            user: creator,
            original_starts_at: 1.day.from_now,
            description: "Discuss the launch",
            location: "Room 5",
            url: "https://example.com/launch",
          )
        attendee = Fabricate(:user)
        event.create_invitees(
          [{ user_id: attendee.id, status: DiscourseEvents::Events::Invitee.statuses[:going] }],
        )

        get "/discourse-post-event/events.json", params: { include_card: "true" }

        expect(response.status).to eq(200)
        card = response.parsed_body["events"].find { |event_json| event_json["id"] == event.id }
        expect(card).to include(
          "creator" => hash_including("username" => creator.username),
          "description" => "Discuss the launch",
          "location" => "Room 5",
          "url" => "https://example.com/launch",
        )
        expect(card["sample_invitees"].map { |invitee| invitee.dig("user", "username") }).to eq(
          [attendee.username],
        )
        expect(card).not_to have_key("description_html")
      end

      it "rejects invalid dates and limits" do
        [
          { after: "garbage" },
          { before: "2025-13-45" },
          { limit: "abc" },
          { limit: "0" },
        ].each do |params|
          get "/discourse-post-event/events.json", params: params

          expect(response.status).to eq(400)
        end
      end

      it "accepts now as the lower date bound" do
        Fabricate(:event, original_starts_at: 1.day.from_now)

        get "/discourse-post-event/events.json", params: { after: "now" }

        expect(response.status).to eq(200)
        expect(response.parsed_body["events"]).not_to be_empty
      end

      it "preserves interval recurrence dates and durations in a normal listing" do
        freeze_time Time.utc(2026, 11, 5)
        Fabricate(
          :event,
          original_starts_at: Time.utc(2026, 11, 6, 14),
          original_ends_at: Time.utc(2026, 11, 6, 15),
          recurrence: "every_two_weeks",
        )

        get "/discourse-post-event/events.json",
            params: {
              after: "2026-11-05",
              before: "2026-12-01",
              limit: 2,
            }

        expect(response.status).to eq(200)
        expect(response.parsed_body["events"].first["occurrences"]).to eq(
          [
            { "starts_at" => "2026-11-06T14:00:00.000Z", "ends_at" => "2026-11-06T15:00:00.000Z" },
            { "starts_at" => "2026-11-20T14:00:00.000Z", "ends_at" => "2026-11-20T15:00:00.000Z" },
          ],
        )
      end

      it "returns the full occurrence limit for a monthly recurrence" do
        freeze_time Time.utc(2026, 11, 5)
        Fabricate(:event, original_starts_at: Time.utc(2026, 11, 6, 14), recurrence: "every_month")

        get "/discourse-post-event/events.json", params: { after: "2026-11-05", limit: 200 }

        expect(response.status).to eq(200)
        expect(response.parsed_body["events"].first["occurrences"].size).to eq(200)
      end

      it "rejects JSON listings more than ten years ahead" do
        freeze_time Time.utc(2026, 11, 5)
        Fabricate(:event, original_starts_at: 1.day.from_now, recurrence: "every_two_weeks")

        get "/discourse-post-event/events.json", params: { after: "2200-01-01", limit: 200 }

        expect(response.status).to eq(400)
      end

      it "rejects ICS listings more than ten years ahead" do
        freeze_time Time.utc(2026, 11, 5)
        Fabricate(:event, original_starts_at: 1.day.from_now, recurrence: "every_two_weeks")

        get "/discourse-post-event/events.ics",
            params: {
              after: "2200-01-01",
              before: "2201-01-01",
            }

        expect(response.status).to eq(400)
      end

      it "filters by tags, text, and status" do
        tag = Fabricate(:tag, name: "launch")
        tagged_event =
          Fabricate(
            :event,
            original_starts_at: 1.day.from_now,
            name: "Launch briefing",
            location: "Room 5",
            post: Fabricate(:post, topic: Fabricate(:topic, tags: [tag])),
          )
        private_event =
          Fabricate(
            :event,
            original_starts_at: 2.days.from_now,
            status: DiscourseEvents::Events::Event.statuses[:private],
            url: "https://example.com/meeting",
          )

        get "/discourse-post-event/events.json", params: { tags: [tag.name] }
        expect(response.parsed_body["events"].pluck("id")).to contain_exactly(tagged_event.id)

        get "/discourse-post-event/events.json", params: { search: "briefing" }
        expect(response.parsed_body["events"].pluck("id")).to contain_exactly(tagged_event.id)

        get "/discourse-post-event/events.json", params: { status: "private" }
        expect(response.parsed_body["events"].pluck("id")).to contain_exactly(private_event.id)
      end

      it "filters untagged events within the selected category" do
        category = Fabricate(:category)
        untagged =
          Fabricate(:event, post: Fabricate(:post, topic: Fabricate(:topic, category: category)))
        tagged =
          Fabricate(
            :event,
            post:
              Fabricate(
                :post,
                topic: Fabricate(:topic, category: category, tags: [Fabricate(:tag)]),
              ),
          )
        Fabricate(:event)

        get "/discourse-post-event/events.json", params: { category_id: category.id, no_tags: true }
        expect(response.status).to eq(200)
        expect(response.parsed_body["events"].pluck("id")).to contain_exactly(untagged.id)

        get "/discourse-post-event/events.json",
            params: {
              category_id: category.id,
              no_tags: false,
            }
        expect(response.parsed_body["events"].pluck("id")).to contain_exactly(
          untagged.id,
          tagged.id,
        )
      end

      it "returns events in ICS format" do
        event1 = Fabricate(:event, original_starts_at: 1.day.from_now, name: "Test Event 1")
        event2 = Fabricate(:event, original_starts_at: 2.days.from_now, name: "Test Event 2")

        get "/discourse-post-event/events.ics"

        expect(response.status).to eq(200)
        expect(response.content_type).to include("text/calendar")

        event_ids_sorted = [event1.id, event2.id].sort.join("-")
        expected_filename = "events-#{Digest::SHA1.hexdigest(event_ids_sorted)}.ics"
        expect(response.headers["Content-Disposition"]).to eq(
          "attachment; filename=\"#{expected_filename}\"",
        )

        body = response.body
        calendar_name =
          I18n.t(
            "discourse_events.calendar_subscriptions.all_events_feed_name",
            site_title: SiteSetting.title,
          )
        expect(body).to include("BEGIN:VCALENDAR")
        expect(body).to include("END:VCALENDAR")
        expect(body).to include("X-WR-CALNAME:#{IcalEncoder.encode(calendar_name)}")
        expect(body).to include("BEGIN:VEVENT")
        expect(body).to include("END:VEVENT")
        expect(body).to include("SUMMARY:Test Event 1")
        expect(body).to include("SUMMARY:Test Event 2")
      end

      it "includes the location and description in ICS format" do
        event =
          Fabricate(
            :event,
            original_starts_at: 1.day.from_now,
            name: "Tech Conference",
            location: "https://meet.google.com/abc-defg-hij",
            description: "Bring your laptop and questions!",
            url: "https://example.com/event-info",
          )

        get "/discourse-post-event/events.ics"

        expect(response.status).to eq(200)
        expect(response.content_type).to include("text/calendar")

        body = response.body
        expect(body).to include("SUMMARY:Tech Conference")
        expect(body).to include("LOCATION:https://meet.google.com/abc-defg-hij")
        expect(body).to include("DESCRIPTION:Bring your laptop and questions!")
        expect(body).to include("URL:https://example.com/event-info")
      end

      it "preserves URI delimiters in URL fields while escaping text fields" do
        event =
          Fabricate(
            :event,
            original_starts_at: 1.day.from_now,
            name: "Conference, day; one",
            location: "Room A, floor 2; west",
            description: "Agenda, demos; questions",
            url: "https://example.com/events?tags=one,two;sort=asc&name=tom",
          )

        get "/discourse-post-event/events.ics"

        expect(response.status).to eq(200)
        expect(response.body).to include("SUMMARY:Conference\\, day\\; one")
        expect(response.body).to include("LOCATION:Room A\\, floor 2\\; west")
        expect(response.body).to include("DESCRIPTION:Agenda\\, demos\\; questions")
        expect(response.body).to include("URL:#{event.url}")
      end

      it "strips CR/LF from URL fields so a stored URL cannot inject ICS properties" do
        # Written past validation: the encoder has to hold for imported or legacy rows.
        Fabricate(:event, original_starts_at: 1.day.from_now).update_column(
          :url,
          "https://example.com/\r\nX-INJECTED:evil\r\n",
        )

        get "/discourse-post-event/events.ics"

        expect(response.status).to eq(200)
        expect(response.body).to include("URL:https://example.com/X-INJECTED:evil")
        expect(response.body).not_to match(/^X-INJECTED:evil$/)
      end

      it "does not HTML-encode ampersands in ICS format" do
        Fabricate(
          :event,
          original_starts_at: 1.day.from_now,
          name: "Tom & Jerry",
          location: "Room A & B",
          description: "Q & A session",
          url: "https://example.com/event?a=1&b=2",
        )

        get "/discourse-post-event/events.ics"

        expect(response.body).to include("SUMMARY:Tom & Jerry")
        expect(response.body).not_to include("&amp;")
      end

      it "does not HTML-encode the topic title used as the ICS summary" do
        event = Fabricate(:event, original_starts_at: 1.day.from_now)
        event.post.topic.update!(title: "Rock & Roll Music Festival 2026")

        get "/discourse-post-event/events.ics"

        expect(response.body).to include("SUMMARY:Rock & Roll Music Festival 2026")
      end

      it "handles ICS events without a location or description" do
        event = Fabricate(:event, original_starts_at: 1.day.from_now, name: "Simple Event")

        get "/discourse-post-event/events.ics"

        expect(response.status).to eq(200)
        body = response.body
        expect(body).to include("SUMMARY:Simple Event")
        # Should still generate valid ICS even without LOCATION/DESCRIPTION
        expect(body).to include("BEGIN:VEVENT")
        expect(body).to include("END:VEVENT")
      end

      it "includes the post URL when no custom description is set" do
        event =
          Fabricate(:event, original_starts_at: 1.day.from_now, name: "Event Without Description")

        get "/discourse-post-event/events.ics"

        expect(response.status).to eq(200)
        body = response.body

        description_line = body.lines.find { |l| l.start_with?("DESCRIPTION:") }
        post_url = "#{Discourse.base_url}#{event.post.url}"

        expect(description_line).to include(post_url)
      end

      it "excludes events older than 3 months from ics feed by default" do
        recent_event = Fabricate(:event, original_starts_at: 1.day.from_now, name: "Future Event")
        old_event = Fabricate(:event, original_starts_at: 4.months.ago, name: "Old Event")

        get "/discourse-post-event/events.ics"

        expect(response.status).to eq(200)
        body = response.body
        expect(body).to include("SUMMARY:Future Event")
        expect(body).not_to include("SUMMARY:Old Event")
      end

      it "expands recurring events into multiple occurrences" do
        Fabricate(
          :event,
          original_starts_at: 1.day.from_now,
          original_ends_at: 1.day.from_now + 1.hour,
          recurrence: "every_week",
          name: "Weekly Standup",
        )

        get "/discourse-post-event/events.ics"

        expect(response.status).to eq(200)
        body = response.body
        occurrences = body.scan("SUMMARY:Weekly Standup").size
        expect(occurrences).to be > 1
        expect(occurrences).to be <= 52
      end

      it "gives recurring and non-recurring events unique UIDs" do
        Fabricate(
          :event,
          original_starts_at: 1.day.from_now,
          recurrence: "every_week",
          name: "Recurring",
        )
        Fabricate(:event, original_starts_at: 2.days.from_now, name: "One-off")

        get "/discourse-post-event/events.ics"

        body = response.body
        uids = body.scan(/^UID:(.+)$/).flatten
        expect(uids.size).to eq(uids.uniq.size)
      end

      it "skips events with nil starts_at in ics feed" do
        event = Fabricate(:event, original_starts_at: 1.day.from_now, name: "Valid Event")

        get "/discourse-post-event/events.ics"

        expect(response.status).to eq(200)
        expect(response.body).to include("SUMMARY:Valid Event")
      end

      describe "with all-day events" do
        before { freeze_time Time.utc(2026, 3, 1, 12) }

        it "emits all-day events as DATE values with an exclusive end date" do
          Fabricate(
            :event,
            original_starts_at: Time.utc(2026, 3, 12),
            original_ends_at: Time.utc(2026, 3, 14).end_of_day,
            all_day: true,
            name: "All Day Conference",
          )

          get "/discourse-post-event/events.ics"

          expect(response.status).to eq(200)
          body = response.body
          expect(body).to include("SUMMARY:All Day Conference")
          expect(body).to include("DTSTART;VALUE=DATE:20260312")
          expect(body).to include("DTEND;VALUE=DATE:20260315")
          expect(body).not_to include("DTSTART:20260312T000000Z")
        end

        it "emits a single-day all-day event spanning one day" do
          Fabricate(
            :event,
            original_starts_at: Time.utc(2026, 3, 12),
            original_ends_at: nil,
            all_day: true,
            name: "All Day Holiday",
          )

          get "/discourse-post-event/events.ics"

          expect(response.status).to eq(200)
          body = response.body
          expect(body).to include("DTSTART;VALUE=DATE:20260312")
          expect(body).to include("DTEND;VALUE=DATE:20260313")
        end

        it "emits recurring all-day occurrences as DATE values" do
          Fabricate(
            :event,
            original_starts_at: Time.utc(2026, 3, 12),
            all_day: true,
            recurrence: "every_week",
            name: "Weekly All Day",
          )

          get "/discourse-post-event/events.ics"

          expect(response.status).to eq(200)
          body = response.body
          expect(body.scan("DTSTART;VALUE=DATE:").size).to be > 1
          expect(body).not_to match(/DTSTART:\d{8}T\d{6}Z/)
          expect(body).to include("DTSTART;VALUE=DATE:20260312")
          expect(body).to include("DTEND;VALUE=DATE:20260313")
        end
      end

      context "when include_interested is requested for an attending user" do
        fab!(:target_user, :user)
        fab!(:going_event) do
          Fabricate(:event, original_starts_at: 1.day.from_now, name: "Going Event")
        end
        fab!(:interested_event) do
          Fabricate(:event, original_starts_at: 2.days.from_now, name: "Interested Event")
        end

        let(:events_params) { { attending_user: target_user.username, include_interested: true } }

        before do
          going_event.create_invitees(
            [{ user_id: target_user.id, status: Invitee.statuses[:going] }],
          )
          interested_event.create_invitees(
            [{ user_id: target_user.id, status: Invitee.statuses[:interested] }],
          )
        end

        it "does not expose interested events to anonymous requests" do
          get "/discourse-post-event/events.json", params: events_params

          expect(response.status).to eq(200)
          expect(response.parsed_body["events"].pluck("id")).to contain_exactly(going_event.id)
        end

        it "includes interested events for the same authenticated user" do
          sign_in(target_user)

          get "/discourse-post-event/events.json", params: events_params

          expect(response.status).to eq(200)
          expect(response.parsed_body["events"].pluck("id")).to contain_exactly(
            going_event.id,
            interested_event.id,
          )
        end

        it "includes interested events for the owner's user api key feed" do
          user_api_key =
            Fabricate(
              :user_api_key,
              user: target_user,
              scopes: [
                Fabricate.build(:user_api_key_scope, name: "discourse-calendar:events_calendar"),
              ],
            )

          get "/discourse-post-event/events.ics",
              params: events_params.merge(user_api_key: user_api_key.key)

          expect(response.status).to eq(200)
          calendar_name =
            I18n.t(
              "discourse_events.calendar_subscriptions.my_events_feed_name",
              site_title: SiteSetting.title,
            )
          expect(response.body).to include("X-WR-CALNAME:#{IcalEncoder.encode(calendar_name)}")
          expect(response.body).to include("SUMMARY:Going Event")
          expect(response.body).to include("SUMMARY:Interested Event")
        end
      end

      context "when the attending user RSVPed to a recurring event" do
        fab!(:target_user, :user)
        fab!(:recurring_event) do
          Fabricate(
            :event,
            original_starts_at: 1.day.from_now,
            original_ends_at: 1.day.from_now + 1.hour,
            recurrence: "every_week",
            name: "Weekly Standup",
          )
        end

        before { sign_in(target_user) }

        it "returns only the current occurrence when they RSVPed to a single occurrence" do
          Invitee.create_attendance!(target_user.id, recurring_event.id, :going, recurring: false)

          get "/discourse-post-event/events.json", params: { attending_user: target_user.username }

          expect(response.status).to eq(200)
          event_json = response.parsed_body["events"].find { |e| e["id"] == recurring_event.id }
          expect(event_json["occurrences"].size).to eq(1)
          expect(event_json["occurrences"].first["starts_at"]).to eq(event_json["starts_at"])
        end

        it "returns the whole series when they RSVPed to every occurrence" do
          Invitee.create_attendance!(target_user.id, recurring_event.id, :going, recurring: true)

          get "/discourse-post-event/events.json", params: { attending_user: target_user.username }

          expect(response.status).to eq(200)
          event_json = response.parsed_body["events"].find { |e| e["id"] == recurring_event.id }
          expect(event_json["occurrences"].size).to be > 1
        end
      end

      context "with an all-day event" do
        it "returns date-only strings for starts_at and ends_at" do
          Fabricate(
            :event,
            original_starts_at: Time.utc(2026, 3, 12),
            original_ends_at: Time.utc(2026, 3, 14),
            all_day: true,
          )

          get "/discourse-post-event/events.json"

          expect(response.status).to eq(200)
          event = response.parsed_body["events"].first
          expect(event["starts_at"]).to eq("2026-03-12")
          expect(event["ends_at"]).to eq("2026-03-14")
          expect(event["all_day"]).to eq(true)
        end

        it "serializes recurring no-end occurrences as a single day" do
          freeze_time Time.utc(2026, 3, 1, 12)
          Fabricate(
            :event,
            original_starts_at: Time.utc(2026, 2, 1),
            all_day: true,
            recurrence: "every_week",
          )

          get "/discourse-post-event/events.json"

          expect(response.status).to eq(200)
          occurrence = response.parsed_body["events"].first["occurrences"].first
          expect(occurrence["ends_at"]).to eq(occurrence["starts_at"])
        end
      end

      context "when filtering by category" do
        let(:user) { Fabricate(:user, admin: true, refresh_auto_groups: true) }

        before { sign_in(user) }

        fab!(:category)

        fab!(:subcategory) do
          Fabricate(:category, parent_category: category, name: "category subcategory")
        end

        fab!(:event_1) do
          Fabricate(
            :event,
            original_starts_at: 2.days.from_now,
            post: Fabricate(:post, post_number: 1, topic: Fabricate(:topic, category: category)),
          )
        end

        fab!(:event_2) do
          Fabricate(
            :event,
            original_starts_at: 1.day.from_now,
            post: Fabricate(:post, post_number: 1, topic: Fabricate(:topic, category: subcategory)),
          )
        end

        fab!(:event_3) do
          Fabricate(
            :event,
            post: Fabricate(:post, post_number: 1, topic: Fabricate(:topic, category: category)),
            original_starts_at: 10.days.ago,
            original_ends_at: 9.days.ago,
          )
        end

        it "can filter the event by category" do
          get "/discourse-post-event/events.json?category_id=#{category.id}"

          expect(response.status).to eq(200)
          events = response.parsed_body["events"]
          expect(events.length).to eq(2) # Now includes expired event_3
          event_ids = events.map { |e| e["id"] }
          expect(event_ids).to include(event_1.id)
          expect(event_ids).to include(event_3.id)
        end

        it "includes subcategory events when param provided" do
          get "/discourse-post-event/events.json?category_id=#{category.id}&include_subcategories=true"

          expect(response.status).to eq(200)
          events = response.parsed_body["events"]
          expect(events.length).to eq(3) # Now includes expired event_3
          expect(events).to match_array(
            [
              hash_including("id" => event_1.id),
              hash_including("id" => event_2.id),
              hash_including("id" => event_3.id),
            ],
          )
        end

        it "limits the number of events returned when limit param provided" do
          get "/discourse-post-event/events.json?category_id=#{category.id}&include_subcategories=true&limit=1"

          expect(response.status).to eq(200)
          events = response.parsed_body["events"]
          expect(events.length).to eq(1)
          expect(events[0]["id"]).to eq(event_3.id) # Expired event sorts first (NULL starts_at)
        end

        it "filters events before the provided datetime if before param provided" do
          get "/discourse-post-event/events.json?category_id=#{category.id}&include_subcategories=true&before=#{event_2.starts_at}"

          expect(response.status).to eq(200)
          events = response.parsed_body["events"]
          expect(events.length).to eq(1)
          expect(events[0]["id"]).to eq(event_3.id)
        end
      end
    end

    describe "#agenda" do
      before do
        SiteSetting.discourse_events_enabled = true
        SiteSetting.discourse_post_event_enabled = true
        freeze_time Time.utc(2026, 11, 27)
      end

      it "rate limits anonymous requests per IP and signed-in requests per account" do
        RateLimiter.enable
        params = { after: "2026-01-01", before: "2027-01-01" }
        30.times { RateLimiter.new(nil, "events-agenda-127.0.0.1", 30, 1.minute).performed! }

        get "/discourse-post-event/events/agenda.json", params: params
        expect(response.status).to eq(429)
        get "/discourse-post-event/events/agenda.json",
            params: params,
            headers: {
              "REMOTE_ADDR" => "203.0.113.1",
            }
        expect(response.status).to eq(200)
        get "/discourse-post-event/events.json", params: params
        expect(response.status).to eq(200)

        user = Fabricate(:user)
        sign_in(user)
        30.times { RateLimiter.new(user, "events-agenda", 30, 1.minute).performed! }
        get "/discourse-post-event/events/agenda.json",
            params: params,
            headers: {
              "REMOTE_ADDR" => "203.0.113.2",
            }
        expect(response.status).to eq(429)
      end

      it "prunes recurring series outside the requested side before instantiating them" do
        earlier =
          Fabricate(
            :event,
            original_starts_at: Time.utc(2026, 1, 1),
            original_ends_at: nil,
            recurrence: "every_week",
            recurrence_until: Time.utc(2026, 3, 1),
          )
        later =
          Fabricate(
            :event,
            original_starts_at: Time.utc(2026, 10, 1),
            original_ends_at: nil,
            recurrence: "every_week",
          )
        %w[earlier later].each do |direction|
          [
            { anchor: "2026-07-01" },
            {
              anchor: direction == "earlier" ? "2027-01-01" : "2026-01-01",
              cursor_time: "2026-07-01T00:00:00Z",
              cursor_id: 1,
            },
          ].each do |position|
            loaded_events = 0
            subscriber = ->(*args) do
              payload = args.last
              loaded_events += payload[:record_count] if payload[:class_name] ==
                "DiscourseEvents::Events::Event"
            end
            ActiveSupport::Notifications.subscribed(subscriber, "instantiation.active_record") do
              get "/discourse-post-event/events/agenda.json",
                  params: {
                    after: "2026-01-01",
                    before: "2027-01-01",
                    direction:,
                    **position,
                  }
            end

            expect(response.status).to eq(200)
            expect(response.parsed_body["events"].map { |event| event["id"] }).to eq(
              [direction == "earlier" ? earlier.id : later.id],
            )
            expect(loaded_events).to eq(1)
          end
        end
      end

      it "generates at most a year of occurrences for any duration or cursor" do
        start = Time.utc(2000, 1, 1, 9)
        [1.hour, 200.years].each do |duration|
          Fabricate(
            :event,
            original_starts_at: start,
            original_ends_at: start + duration,
            recurrence: "every_day",
          )
        end
        generated = Hash.new(0)
        trace = TracePoint.new(:call) { |call| generated[call.self.id] += 1 }
        params = {
          after: "2026-01-01",
          before: "2027-01-01",
          anchor: "2026-11-27",
          timezone: "UTC",
        }

        [
          {},
          { cursor_time: "1900-01-01T00:00:00Z", cursor_id: 1 },
          { direction: "earlier" },
          { direction: "earlier", cursor_time: "2100-01-01T00:00:00Z", cursor_id: 1 },
        ].each do |position|
          generated.clear
          trace.enable(
            target: DiscourseEvents::Events::Event.instance_method(:derive_next_ends_at),
          ) { agenda_page(params.merge(position)) }

          expect(generated.values.max).to be <= 370
        end
      end

      it "keeps the final recurring occurrence while it is still ongoing" do
        event =
          Fabricate(
            :event,
            original_starts_at: Time.utc(2026, 11, 16),
            original_ends_at: Time.utc(2026, 11, 21),
            recurrence: "every_week",
            recurrence_until: Time.utc(2026, 11, 23),
          )

        get "/discourse-post-event/events/agenda.json",
            params: {
              after: "2026-01-01",
              before: "2027-01-01",
              anchor: "2026-11-27",
              timezone: "UTC",
            }

        expect(response.status).to eq(200)
        expect(response.parsed_body["events"].map { |item| item["id"] }).to eq([event.id])
        expect(response.parsed_body["events"].first["occurrences"]).to eq(
          [{ "starts_at" => "2026-11-23T00:00:00.000Z", "ends_at" => "2026-11-28T00:00:00.000Z" }],
        )
      end

      it "includes a final recurring occurrence spanning New Year in both paging directions" do
        event =
          Fabricate(
            :event,
            original_starts_at: Time.utc(2025, 12, 22, 20),
            original_ends_at: Time.utc(2025, 12, 27, 20),
            recurrence: "every_week",
            recurrence_until: Time.utc(2025, 12, 29, 21),
          )

        overnight =
          Fabricate(
            :event,
            original_starts_at: Time.utc(2025, 12, 30, 23, 30),
            original_ends_at: nil,
            recurrence: "every_day",
            recurrence_until: Time.utc(2025, 12, 31, 23, 45),
          )

        { "later" => "2026-01-01", "earlier" => "2026-01-10" }.each do |direction, anchor|
          get "/discourse-post-event/events/agenda.json",
              params: {
                after: "2026-01-01",
                before: "2027-01-01",
                anchor:,
                direction:,
                timezone: "UTC",
              }

          expect(response.status).to eq(200)
          expect(
            response.parsed_body["events"].to_h { |item| [item["id"], item["occurrences"]] },
          ).to eq(
            event.id => [
              {
                "starts_at" => "2025-12-29T20:00:00.000Z",
                "ends_at" => "2026-01-03T20:00:00.000Z",
              },
            ],
            overnight.id => [
              {
                "starts_at" => "2025-12-31T23:30:00.000Z",
                "ends_at" => "2026-01-01T00:30:00.000Z",
              },
            ],
          )
        end
      end

      it "partitions timed events at midnight by their exclusive end" do
        midnight = Time.utc(2026, 1, 1)
        ongoing =
          Fabricate(:event, original_starts_at: midnight - 30.minutes, original_ends_at: nil)
        ended = Fabricate(:event, original_starts_at: midnight - 1.hour, original_ends_at: midnight)
        series =
          Fabricate(
            :event,
            original_starts_at: midnight - 1.week - 1.hour,
            original_ends_at: midnight - 1.week,
            recurrence: "every_week",
            recurrence_until: midnight,
          )

        [
          ["2026-01-01", "2026-01-01", "later", [ongoing.id]],
          ["2026-01-01", "2026-01-10", "earlier", [ongoing.id]],
          ["2025-12-31", "2026-01-01", "later", [ongoing.id]],
          ["2025-12-31", "2026-01-01", "earlier", [ended.id, series.id]],
        ].each do |after, anchor, direction, expected_ids|
          get "/discourse-post-event/events/agenda.json",
              params: {
                after:,
                before: "2026-02-01",
                anchor:,
                direction:,
                timezone: "UTC",
              }

          expect(response.status).to eq(200)
          expect(response.parsed_body["events"].pluck("id")).to match_array(expected_ids)
        end
      end

      it "uses the effective end of the first recurrence at the year boundary" do
        user = Fabricate(:user)
        ends_at = Time.utc(2026, 1, 1)
        events =
          [ends_at - 1.hour, ends_at - 30.minutes].map do |starts_at|
            event =
              Fabricate(
                :event,
                original_starts_at: starts_at,
                original_ends_at: nil,
                recurrence: "every_week",
                recurrence_until: starts_at.end_of_day,
              )
            event.create_invitees(
              [
                {
                  user_id: user.id,
                  status: DiscourseEvents::Events::Invitee.statuses[:going],
                  recurring: false,
                },
              ],
            )
            event
          end
        sign_in(user)

        [nil, user.username].each do |attending_user|
          get "/discourse-post-event/events/agenda.json",
              params: {
                after: "2026-01-01",
                before: "2027-01-01",
                attending_user:,
              }

          expect(response.status).to eq(200)
          expect(response.parsed_body["events"]).to contain_exactly(
            a_hash_including(
              "id" => events.last.id,
              "occurrences" => [{ "starts_at" => "2025-12-31T23:30:00.000Z", "ends_at" => nil }],
            ),
          )
        end
      end

      it "keeps floating final occurrences across the extreme timezone offsets" do
        events =
          %w[Pacific/Kiritimati Etc/GMT+12].map do |timezone|
            final_start = Time.find_zone!(timezone).local(2026, 11, 27)
            Fabricate(
              :event,
              original_starts_at: final_start - 1.week,
              original_ends_at: nil,
              recurrence: "every_week",
              recurrence_until: final_start.end_of_day,
              timezone:,
              show_local_time: true,
            )
          end

        %w[Pacific/Kiritimati Etc/GMT+12].each do |timezone|
          zone = Time.find_zone!(timezone)
          get "/discourse-post-event/events/agenda.json",
              params: {
                after: zone.local(2026, 1, 1).iso8601,
                before: zone.local(2027, 1, 1).iso8601,
                anchor: zone.local(2026, 11, 27).iso8601,
                timezone:,
              }

          expect(response.status).to eq(200)
          expect(response.parsed_body["events"].map { |event| event["id"] }).to contain_exactly(
            *events.map(&:id),
          )
          expect(
            response.parsed_body["events"].flat_map do |event|
              event["occurrences"].map { |occurrence| occurrence["starts_at"] }
            end,
          ).to eq(%w[2026-11-27T00:00:00 2026-11-27T00:00:00])
        end
      end

      it "keeps an end-less all-day series on the correct side of the anchor" do
        event =
          Fabricate(
            :event,
            original_starts_at: Time.utc(2026, 11, 19),
            original_ends_at: nil,
            recurrence: "every_week",
            recurrence_until: Time.utc(2026, 11, 26),
            all_day: true,
          )
        params = {
          after: "2026-01-01T00:00:00-03:00",
          before: "2027-01-01T00:00:00-03:00",
          anchor: "2026-11-27T00:00:00-03:00",
          timezone: "America/Sao_Paulo",
        }

        get "/discourse-post-event/events/agenda.json", params: params
        expect(response.parsed_body["events"]).to eq([])

        get "/discourse-post-event/events/agenda.json", params: params.merge(direction: "earlier")
        expect(response.parsed_body["events"].map { |item| item["id"] }).to eq([event.id])
        expect(response.parsed_body["events"].first["occurrences"].last["starts_at"]).to eq(
          "2026-11-26",
        )
      end

      it "keeps earlier floating occurrences whose UTC start is after the anchor instant" do
        event =
          Fabricate(
            :event,
            original_starts_at: Time.utc(2026, 11, 27),
            original_ends_at: nil,
            recurrence: "every_week",
            timezone: "Etc/GMT+12",
            show_local_time: true,
          )

        get "/discourse-post-event/events/agenda.json",
            params: {
              after: "2026-01-01T00:00:00+13:00",
              before: "2027-01-01T00:00:00+13:00",
              anchor: "2026-11-27T00:00:00+13:00",
              timezone: "Pacific/Auckland",
              direction: "earlier",
            }

        expect(response.status).to eq(200)
        expect(response.parsed_body["events"].map { |item| item["id"] }).to eq([event.id])
        expect(response.parsed_body["events"].first["occurrences"].first["starts_at"]).to eq(
          "2026-11-26T12:00:00",
        )
      end

      it "uses displayed dates at both year boundaries for all-day and floating events" do
        events =
          [Time.utc(2026, 1, 1), Time.utc(2026, 12, 31), Time.utc(2027, 1, 1)].flat_map do |date|
            [
              Fabricate(:event, original_starts_at: date, original_ends_at: nil, all_day: true),
              Fabricate(
                :event,
                original_starts_at: date - 14.hours,
                original_ends_at: nil,
                timezone: "Pacific/Kiritimati",
                show_local_time: true,
              ),
              Fabricate(
                :event,
                original_starts_at: date,
                original_ends_at: nil,
                all_day: true,
                recurrence: "every_week",
                recurrence_until: date + 1.day,
              ),
            ]
          end

        %w[-03:00 +13:00].each do |offset|
          [2026, 2027].each do |year|
            get "/discourse-post-event/events/agenda.json",
                params: {
                  after: "#{year}-01-01T00:00:00#{offset}",
                  before: "#{year + 1}-01-01T00:00:00#{offset}",
                }

            expect(response.status).to eq(200)
            expected = year == 2026 ? events.first(6) : events.last(3)
            expect(response.parsed_body["events"].map { |event| event["id"] }).to contain_exactly(
              *expected.map(&:id),
            )
            expect(response.parsed_body["has_later"]).to eq(false)
          end
        end
      end

      it "keeps today's all-day and floating-time events on the upcoming side in both UTC offsets" do
        all_day =
          Fabricate(
            :event,
            original_starts_at: Time.utc(2026, 11, 27),
            original_ends_at: nil,
            all_day: true,
          )
        floating =
          Fabricate(
            :event,
            original_starts_at: Time.utc(2026, 11, 27, 1),
            original_ends_at: nil,
            timezone: "UTC",
            show_local_time: true,
          )
        past =
          Fabricate(
            :event,
            original_starts_at: Time.utc(2026, 11, 26),
            original_ends_at: nil,
            all_day: true,
          )

        %w[-03:00 +13:00].each do |offset|
          params = {
            after: "2026-01-01T00:00:00#{offset}",
            before: "2027-01-01T00:00:00#{offset}",
            anchor: "2026-11-27T00:00:00#{offset}",
          }
          get "/discourse-post-event/events/agenda.json", params: params

          expect(response.status).to eq(200)
          expect(response.parsed_body["events"].map { |event| event["id"] }).to contain_exactly(
            all_day.id,
            floating.id,
          )
          expect(response.parsed_body["has_earlier"]).to eq(true)

          get "/discourse-post-event/events/agenda.json", params: params.merge(direction: "earlier")

          expect(response.parsed_body["events"].map { |event| event["id"] }).to eq([past.id])
        end
      end

      it "paginates mixed floating and timed events in their displayed order" do
        timed =
          [1, 2].map { |hour| Fabricate(:event, original_starts_at: Time.utc(2026, 11, 28, hour)) }
        floating =
          Fabricate(
            :event,
            original_starts_at: Time.utc(2026, 11, 28, 4),
            timezone: "Eastern Time (US & Canada)",
            show_local_time: true,
          )
        params = {
          after: "2026-01-01",
          before: "2027-01-01",
          anchor: "2026-11-27",
          timezone: "UTC",
        }

        stub_const(DiscourseEvents::Events::Agenda, :PAGE_SIZE, 2) do
          first = agenda_page(params)
          expect(first.fetch("events").pluck("id")).to eq([floating.id, timed.first.id])
          expect(first.fetch("events").first.dig("occurrences", 0, "starts_at")).to eq(
            "2026-11-27T23:00:00",
          )

          second = agenda_page(params, cursor: first.fetch("next_cursor"))
          expect(second.fetch("events").pluck("id")).to eq([timed.last.id])
          expect(second.fetch("has_later")).to eq(false)
        end
      end

      it "keeps serialization query counts constant as occurrences increase" do
        Fabricate(:event, original_starts_at: Time.utc(2026, 1, 1, 10), recurrence: "every_day")
        params = { after: "2026-01-01", before: "2026-01-02" }
        get "/discourse-post-event/events/agenda.json", params: params

        one_occurrence =
          track_sql_queries { get "/discourse-post-event/events/agenda.json", params: params }
        expect(response.parsed_body["events"].size).to eq(1)

        many_occurrences =
          track_sql_queries do
            get "/discourse-post-event/events/agenda.json",
                params: params.merge(before: "2027-01-01")
          end
        expect(response.parsed_body["events"].size).to eq(1)
        expect(response.parsed_body["events"].first["occurrences"].size).to eq(200)
        expect(many_occurrences.size).to eq(one_occurrence.size)
      end

      it "allows an earlier request and skips empty months" do
        past = Fabricate(:event, original_starts_at: Time.utc(2026, 2, 1))
        future = Fabricate(:event, original_starts_at: Time.utc(2026, 12, 31))
        Fabricate(:event, original_starts_at: Time.utc(2027, 1, 2))
        params = { after: "2026-01-01", before: "2027-01-01", anchor: "2026-11-27" }

        get "/discourse-post-event/events/agenda.json", params: params

        expect(response.parsed_body["events"].map { |item| item["id"] }).to eq([future.id])
        expect(response.parsed_body).to include("has_earlier" => true, "has_later" => false)

        get "/discourse-post-event/events/agenda.json", params: params.merge(direction: "earlier")

        expect(response.parsed_body["events"].map { |item| item["id"] }).to eq([past.id])
        expect(response.parsed_body["has_earlier"]).to eq(false)
      end

      it "allows one empty request after an exactly full page in either direction" do
        Fabricate(
          :event,
          original_starts_at: Time.utc(2026, 1, 1, 10),
          recurrence: "every_day",
          recurrence_until: Time.utc(2026, 7, 19, 10),
        )
        %w[later earlier].each do |direction|
          params = { after: "2026-01-01", before: "2027-01-01", direction: }
          get "/discourse-post-event/events/agenda.json", params: params
          expect(response.status).to eq(200)
          expect(response.parsed_body["events"].sum { |event| event["occurrences"].size }).to eq(
            200,
          )
          expect(response.parsed_body["has_#{direction}"]).to eq(true)
          cursor = response.parsed_body["next_cursor"]
          get "/discourse-post-event/events/agenda.json",
              params: params.merge(cursor_time: cursor["time"], cursor_id: cursor["id"])
          expect(response.status).to eq(200)
          expect(response.parsed_body["events"]).to eq([])
          expect(response.parsed_body["has_#{direction}"]).to eq(false)
          expect(response.parsed_body["next_cursor"]).to be_nil
        end
      end

      it "merges recurring batches with ordinary events in both directions" do
        recurring =
          [12, 10, 9].map do |hour|
            Fabricate(
              :event,
              original_starts_at: Time.utc(2026, 1, 1, hour),
              recurrence: "every_day",
            )
          end
        single = Fabricate(:event, original_starts_at: Time.utc(2026, 1, 2, 11))
        expected =
          recurring.flat_map do |event|
            365.times.map { |day| [(event.original_starts_at + day.days).to_i, event.id] }
          end
        expected << [single.original_starts_at.to_i, single.id]
        expected.sort!

        stub_const(DiscourseEvents::Events::Agenda, :RECURRING_BATCH_SIZE, 2) do
          %w[later earlier].each do |direction|
            params = { after: "2026-01-01", before: "2027-01-01", direction: }
            collected = []
            6.times do
              get "/discourse-post-event/events/agenda.json", params: params
              expect(response.status).to eq(200)
              page =
                response.parsed_body["events"]
                  .flat_map do |event|
                    event["occurrences"].map do |occurrence|
                      [Time.iso8601(occurrence["starts_at"]).to_i, event["id"]]
                    end
                  end
                  .sort
              direction == "later" ? collected.concat(page) : collected.prepend(*page)
              cursor = response.parsed_body["next_cursor"]
              break unless cursor
              params.merge!(cursor_time: cursor["time"], cursor_id: cursor["id"])
            end
            expect(collected).to eq(expected)
          end
        end
      end

      it "shows only the RSVP'd occurrence in My events when it falls inside the year" do
        user = Fabricate(:user)
        event =
          Fabricate(
            :event,
            original_starts_at: Time.utc(2026, 11, 28, 10),
            recurrence: "every_week",
          )
        Fabricate(:event)
        event.create_invitees(
          [
            {
              user_id: user.id,
              status: DiscourseEvents::Events::Invitee.statuses[:going],
              recurring: false,
            },
          ],
        )
        sign_in(user)

        params = { after: "2026-01-01", before: "2027-01-01", attending_user: user.username }
        events = agenda_page(params).fetch("events")
        expect(events.pluck("id")).to eq([event.id])
        expect(events.sole.fetch("occurrences").pluck("starts_at")).to eq(
          ["2026-11-28T10:00:00.000Z"],
        )

        event.event_dates.update_all(starts_at: Time.utc(2027, 1, 2, 10))
        expect(agenda_page(params).fetch("events")).to be_empty
      end

      it "seeks earlier recurring occurrences across a repeated DST hour" do
        timed = Fabricate(:event, original_starts_at: Time.utc(2026, 11, 1, 5, 45))
        recurring =
          Fabricate(
            :event,
            original_starts_at: Time.utc(2026, 11, 1, 6, 30),
            recurrence: "every_day",
            recurrence_until: Time.utc(2026, 11, 1, 6, 30),
            timezone: "UTC",
          )
        params = {
          after: "2026-01-01T00:00:00-05:00",
          before: "2027-01-01T00:00:00-05:00",
          anchor: "2026-11-02T00:00:00-05:00",
          timezone: "America/New_York",
          direction: "earlier",
        }
        stub_const(DiscourseEvents::Events::Agenda, :PAGE_SIZE, 1) do
          first = agenda_page(params)
          expect(first.fetch("events").pluck("id")).to eq([timed.id])

          second = agenda_page(params, cursor: first.fetch("next_cursor"))
          expect(second.fetch("events").pluck("id")).to eq([recurring.id])
        end
      end

      it "pages simultaneous occurrences by id in both directions without omissions" do
        events = Array.new(3) { Fabricate(:event, original_starts_at: Time.utc(2026, 12, 1)) }

        stub_const(DiscourseEvents::Events::Agenda, :PAGE_SIZE, 2) do
          %w[later earlier].each do |direction|
            params = { after: "2026-11-27", before: "2026-12-27", direction: }
            ids = []
            [2, 1].each do |size|
              loaded_events = 0
              subscriber = ->(*args) do
                payload = args.last
                loaded_events += payload[:record_count] if payload[:class_name] ==
                  "DiscourseEvents::Events::Event"
              end
              page =
                ActiveSupport::Notifications.subscribed(
                  subscriber,
                  "instantiation.active_record",
                ) { agenda_page(params) }
              expect(loaded_events).to be <= 2
              batch = page.fetch("events").pluck("id")
              expect(batch.size).to eq(size)
              direction == "later" ? ids.concat(batch) : ids.prepend(*batch)
              cursor = page.fetch("next_cursor")
              break unless cursor
              params.merge!(cursor_time: cursor["time"], cursor_id: cursor["id"])
            end
            expect(ids).to eq(events.map(&:id))
          end
        end
      end

      it "preserves category permissions and filters" do
        category = Fabricate(:category)
        event = Fabricate(:event, post: Fabricate(:post, topic: Fabricate(:topic, category:)))
        Fabricate(:private_event)
        other = Fabricate(:event)
        params = { after: "2026-11-27", before: "2026-12-27" }

        expect(agenda_page(params).fetch("events").pluck("id")).to contain_exactly(
          event.id,
          other.id,
        )
        expect(
          agenda_page(params.merge(category_id: category.id)).fetch("events").pluck("id"),
        ).to eq([event.id])
      end

      it "rejects invalid ranges and cursors" do
        [
          { before: "2028-11-27" },
          { before: "2026-11-26" },
          { direction: "invalid" },
          { cursor_time: "invalid", cursor_id: 1 },
          { cursor_time: "2026-11-28", cursor_id: "invalid" },
        ].each do |invalid|
          get "/discourse-post-event/events/agenda.json",
              params: { after: "2026-11-27", before: "2026-12-27" }.merge(invalid)
          expect(response.status).to eq(400)
        end
      end

      def agenda_page(params, cursor: nil)
        params =
          params.merge(cursor_time: cursor.fetch("time"), cursor_id: cursor.fetch("id")) if cursor
        get "/discourse-post-event/events/agenda.json", params: params
        expect(response.status).to eq(200)
        response.parsed_body
      end
    end

    describe "#invite" do
      context "when anonymous" do
        before do
          SiteSetting.discourse_events_enabled = true
          SiteSetting.discourse_post_event_enabled = true
        end

        fab!(:admin_user) { Fabricate(:user, admin: true, refresh_auto_groups: true) }
        fab!(:topic) { Fabricate(:topic, user: admin_user) }
        fab!(:post_1) { Fabricate(:post, user: admin_user, topic: topic) }
        fab!(:event) { Fabricate(:event, post: post_1) }

        it "requires login for invite" do
          post "/discourse-post-event/events/#{event.id}/invite.json"
          expect(response.status).to eq(403)
        end
      end
    end

    describe "#show" do
      context "with an existing event" do
        before do
          Jobs.run_immediately!
          SiteSetting.discourse_events_enabled = true
          SiteSetting.discourse_post_event_enabled = true
          SiteSetting.displayed_invitees_limit = 3
        end

        let(:user) { Fabricate(:user, admin: true, refresh_auto_groups: true) }
        let(:topic) { Fabricate(:topic, user: user, category: Fabricate(:category)) }
        let(:post1) { Fabricate(:post, user: user, topic: topic) }
        let(:event_1) { Fabricate(:event, post: post1) }

        before { sign_in(user) }

        context "when watching user is not logged" do
          before { sign_out }

          context "when topic is public" do
            it "can see the event" do
              get "/discourse-post-event/events/#{event_1.id}.json"

              expect(response.status).to eq(200)
            end
          end

          context "when topic is not public" do
            before { event_1.post.topic.convert_to_private_message(Discourse.system_user) }

            it "can’t see the event" do
              get "/discourse-post-event/events/#{event_1.id}.json"

              expect(response.status).to eq(404)
            end
          end
        end

        context "with a private event" do
          fab!(:viewer, :user)
          fab!(:invitee, :user)
          fab!(:restricted_group) do
            Fabricate(
              :group,
              visibility_level: Group.visibility_levels[:owners],
              members_visibility_level: Group.visibility_levels[:owners],
            ).tap { |group| group.add(invitee) }
          end
          fab!(:private_event_post) do
            Fabricate(
              :post,
              user: Fabricate(:user, admin: true, refresh_auto_groups: true),
              topic: Fabricate(:topic, category: Fabricate(:category)),
            )
          end
          fab!(:private_event) do
            Fabricate(
              :event,
              post: private_event_post,
              status: DiscourseEvents::Events::Event.statuses[:private],
              raw_invitees: [restricted_group.name],
            )
          end

          before do
            private_event.create_invitees(
              [{ user_id: invitee.id, status: Invitee.statuses[:going] }],
            )
            sign_in(viewer)
          end

          it "does not serialize invitee details for non-invited viewers who cannot see the invited group" do
            get "/discourse-post-event/events/#{private_event.id}.json"

            expect(response.status).to eq(200)
            event = response.parsed_body["event"]
            expect(event).not_to have_key("raw_invitees")
            expect(event).not_to have_key("sample_invitees")
            expect(event).not_to have_key("stats")
            expect(event["should_display_invitees"]).to eq(false)
          end
        end
      end

      context "with a linked chat channel" do
        before do
          SiteSetting.discourse_events_enabled = true
          SiteSetting.discourse_post_event_enabled = true
        end

        fab!(:admin_user) { Fabricate(:user, admin: true, refresh_auto_groups: true) }
        fab!(:category)
        fab!(:topic) { Fabricate(:topic, user: admin_user, category: category) }
        fab!(:post_1) { Fabricate(:post, user: admin_user, topic: topic) }
        fab!(:chat_channel) { Fabricate(:chat_channel, chatable: category) }
        fab!(:event) do
          Fabricate(:event, post: post_1, chat_enabled: true, chat_channel: chat_channel)
        end
        fab!(:chat_message) do
          Fabricate(
            :chat_message,
            chat_channel: chat_channel,
            user: admin_user,
            message: "private chat message body",
          )
        end

        before { chat_channel.update!(last_message: chat_message) }

        context "when the viewer is anonymous" do
          before do
            SiteSetting.chat_enabled = true
            SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
          end

          it "does not include the chat channel block or last message body" do
            get "/discourse-post-event/events/#{event.id}.json"

            expect(response.status).to eq(200)
            expect(response.parsed_body["event"]).not_to have_key("channel")
            expect(response.body).not_to include("private chat message body")
          end
        end

        context "when the viewer cannot join the chat channel" do
          fab!(:viewer, :user)

          before do
            SiteSetting.chat_enabled = true
            SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:staff]
            sign_in(viewer)
          end

          it "does not include the chat channel block or last message body" do
            get "/discourse-post-event/events/#{event.id}.json"

            expect(response.status).to eq(200)
            expect(response.parsed_body["event"]).not_to have_key("channel")
            expect(response.body).not_to include("private chat message body")
          end
        end

        context "when the viewer can join the chat channel" do
          before do
            SiteSetting.chat_enabled = true
            SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
            sign_in(admin_user)
          end

          it "includes the chat channel block with the last message body" do
            get "/discourse-post-event/events/#{event.id}.json"

            expect(response.status).to eq(200)
            expect(response.parsed_body["event"]["channel"]).to be_present
            expect(response.body).to include("private chat message body")
          end
        end
      end
    end

    describe "#destroy" do
      context "with an existing event" do
        before do
          Jobs.run_immediately!
          SiteSetting.discourse_events_enabled = true
          SiteSetting.discourse_post_event_enabled = true
          SiteSetting.displayed_invitees_limit = 3
        end

        let(:user) { Fabricate(:user, admin: true, refresh_auto_groups: true) }
        let(:topic) { Fabricate(:topic, user: user, category: Fabricate(:category)) }
        let(:post1) { Fabricate(:post, user: user, topic: topic) }
        let(:event_1) { Fabricate(:event, post: post1) }

        before { sign_in(user) }

        context "when acting user has created the event" do
          it "destroys a event" do
            expect(event_1.persisted?).to be(true)

            channel = "/discourse-post-event/#{event_1.post.topic_id}"
            messages =
              MessageBus
                .track_publish { delete "/discourse-post-event/events/#{event_1.id}.json" }
                .select { |message| message.channel == channel }
            expect(messages.count).to eq(1)
            message = messages.first
            expect(message.channel).to eq(channel)
            expect(message.data[:id]).to eq(event_1.id)
            expect(response.status).to eq(200)
            expect(Event).to_not exist(id: event_1.id)
          end
        end

        context "when acting user has not created the event" do
          let(:lurker) { Fabricate(:user) }

          before { sign_in(lurker) }

          it "doesn’t destroy the event" do
            expect(event_1.persisted?).to be(true)
            delete "/discourse-post-event/events/#{event_1.id}.json"
            expect(response.status).to eq(403)
            expect(Event).to exist(id: event_1.id)
          end
        end
      end

      context "when anonymous" do
        before do
          SiteSetting.discourse_events_enabled = true
          SiteSetting.discourse_post_event_enabled = true
        end

        fab!(:admin_user) { Fabricate(:user, admin: true, refresh_auto_groups: true) }
        fab!(:topic) { Fabricate(:topic, user: admin_user) }
        fab!(:post_1) { Fabricate(:post, user: admin_user, topic: topic) }
        fab!(:event) { Fabricate(:event, post: post_1) }

        it "requires login for destroy" do
          delete "/discourse-post-event/events/#{event.id}.json"
          expect(response.status).to eq(403)
        end
      end
    end

    describe "#csv_bulk_invite" do
      context "with an existing event" do
        before do
          Jobs.run_immediately!
          SiteSetting.discourse_events_enabled = true
          SiteSetting.discourse_post_event_enabled = true
          SiteSetting.displayed_invitees_limit = 3
        end

        let(:user) { Fabricate(:user, admin: true, refresh_auto_groups: true) }
        let(:topic) { Fabricate(:topic, user: user, category: Fabricate(:category)) }
        let(:post1) { Fabricate(:post, user: user, topic: topic) }
        let(:event_1) { Fabricate(:event, post: post1) }

        before { sign_in(user) }

        let(:valid_file) do
          file = Tempfile.new("valid.csv")
          file.write("bob,going\n")
          file.write("sam,interested\n")
          file.write("the_foo_bar_group,not_going\n")
          file.rewind
          file
        end

        let(:empty_file) do
          file = Tempfile.new("invalid.pdf")
          file.rewind
          file
        end

        context "when current user can manage the event" do
          context "when no file is given" do
            it "returns an error" do
              post "/discourse-post-event/events/#{event_1.id}/csv-bulk-invite.json"
              expect(response.parsed_body["error_type"]).to eq("invalid_parameters")
            end
          end

          context "when an empty file is given" do
            it "returns an error" do
              post "/discourse-post-event/events/#{event_1.id}/csv-bulk-invite.json",
                   params: {
                     file: fixture_file_upload(empty_file),
                   }
              expect(response.status).to eq(422)
            end
          end

          context "when a valid file is given" do
            before { Jobs.run_later! }

            it "enqueues the job and returns 200" do
              expect_enqueued_with(
                job: :discourse_post_event_bulk_invite,
                args: {
                  "event_id" => event_1.id,
                  "invitees" => [
                    { "identifier" => "bob", "attendance" => "going" },
                    { "identifier" => "sam", "attendance" => "interested" },
                    { "identifier" => "the_foo_bar_group", "attendance" => "not_going" },
                  ],
                  "recurring" => true,
                  "current_user_id" => user.id,
                },
              ) do
                post "/discourse-post-event/events/#{event_1.id}/csv-bulk-invite.json",
                     params: {
                       file: fixture_file_upload(valid_file),
                       recurring: true,
                     }
              end

              expect(response.status).to eq(200)
            end
          end
        end

        context "when current user can’t manage the event" do
          let(:lurker) { Fabricate(:user) }

          before { sign_in(lurker) }

          it "returns an error" do
            post "/discourse-post-event/events/#{event_1.id}/csv-bulk-invite.json"
            expect(response.status).to eq(403)
          end
        end
      end

      context "with a private event" do
        before do
          Jobs.run_immediately!
          SiteSetting.discourse_events_enabled = true
          SiteSetting.discourse_post_event_enabled = true
          SiteSetting.displayed_invitees_limit = 3
        end

        let(:moderator) { Fabricate(:moderator) }
        let(:topic) { Fabricate(:topic, user: moderator) }
        let(:first_post) { Fabricate(:post, user: moderator, topic: topic) }
        let(:private_event) do
          Fabricate(:event, post: first_post, status: Event.statuses[:private])
        end

        before { sign_in(moderator) }

        def csv_file(content)
          file = Tempfile.new("invites.csv")
          file.write(content)
          file.rewind
          file
        end

        it "doesn't invite a private group" do
          private_group = Fabricate(:group, visibility_level: Group.visibility_levels[:owners])

          file = csv_file("#{private_group.name},going\n")
          params = { file: fixture_file_upload(file) }
          post "/discourse-post-event/events/#{private_event.id}/csv-bulk-invite.json",
               params: params

          expect(response.status).to eq(200)
          private_event.reload
          expect(private_event.raw_invitees).to be_nil
        end

        it "returns 200 when inviting a non-existent group" do
          file = csv_file("non-existent group name,going\n")
          params = { file: fixture_file_upload(file) }
          post "/discourse-post-event/events/#{private_event.id}/csv-bulk-invite.json",
               params: params

          expect(response.status).to eq(200)
        end

        it "doesn't invite a public group with private members" do
          public_group_with_private_members =
            Fabricate(
              :group,
              visibility_level: Group.visibility_levels[:public],
              members_visibility_level: Group.visibility_levels[:owners],
            )

          file = csv_file("#{public_group_with_private_members.name},going\n")
          params = { file: fixture_file_upload(file) }
          post "/discourse-post-event/events/#{private_event.id}/csv-bulk-invite.json",
               params: params

          expect(response.status).to eq(200)
          private_event.reload
          expect(private_event.raw_invitees).to be_nil
        end
      end

      context "when anonymous" do
        before do
          SiteSetting.discourse_events_enabled = true
          SiteSetting.discourse_post_event_enabled = true
        end

        fab!(:admin_user) { Fabricate(:user, admin: true, refresh_auto_groups: true) }
        fab!(:topic) { Fabricate(:topic, user: admin_user) }
        fab!(:post_1) { Fabricate(:post, user: admin_user, topic: topic) }
        fab!(:event) { Fabricate(:event, post: post_1) }

        it "requires login for csv_bulk_invite" do
          post "/discourse-post-event/events/#{event.id}/csv-bulk-invite.json"
          expect(response.status).to eq(403)
        end
      end
    end

    describe "#bulk_invite" do
      context "with an existing event" do
        before do
          Jobs.run_immediately!
          SiteSetting.discourse_events_enabled = true
          SiteSetting.discourse_post_event_enabled = true
          SiteSetting.displayed_invitees_limit = 3
        end

        let(:user) { Fabricate(:user, admin: true, refresh_auto_groups: true) }
        let(:topic) { Fabricate(:topic, user: user, category: Fabricate(:category)) }
        let(:post1) { Fabricate(:post, user: user, topic: topic) }
        let(:event_1) { Fabricate(:event, post: post1) }

        before { sign_in(user) }

        context "when current user can manage the event" do
          context "when no invitees are given" do
            it "returns an error" do
              post "/discourse-post-event/events/#{event_1.id}/bulk-invite.json"
              expect(response.parsed_body["error_type"]).to eq("invalid_parameters")
            end
          end

          context "when empty invitees are given" do
            it "returns an error" do
              post "/discourse-post-event/events/#{event_1.id}/bulk-invite.json",
                   params: {
                     invitees: [],
                   }
              expect(response.status).to eq(400)
            end
          end

          context "when valid invitees are given" do
            before { Jobs.run_later! }

            it "enqueues the job and returns 200" do
              expect_enqueued_with(
                job: :discourse_post_event_bulk_invite,
                args: {
                  "event_id" => event_1.id,
                  "invitees" => [
                    { "identifier" => "bob", "attendance" => "going" },
                    { "identifier" => "sam", "attendance" => "interested" },
                    { "identifier" => "the_foo_bar_group", "attendance" => "not_going" },
                  ],
                  "recurring" => true,
                  "current_user_id" => user.id,
                },
              ) do
                post "/discourse-post-event/events/#{event_1.id}/bulk-invite.json",
                     params: {
                       invitees: [
                         { "identifier" => "bob", "attendance" => "going" },
                         { "identifier" => "sam", "attendance" => "interested" },
                         { "identifier" => "the_foo_bar_group", "attendance" => "not_going" },
                       ],
                       recurring: true,
                     },
                     as: :json
              end

              expect(response.status).to eq(200)
            end
          end
        end

        context "when current user can’t manage the event" do
          let(:lurker) { Fabricate(:user) }

          before { sign_in(lurker) }

          it "returns an error" do
            post "/discourse-post-event/events/#{event_1.id}/bulk-invite.json"
            expect(response.status).to eq(403)
          end
        end
      end

      context "with a private event" do
        before do
          Jobs.run_immediately!
          SiteSetting.discourse_events_enabled = true
          SiteSetting.discourse_post_event_enabled = true
          SiteSetting.displayed_invitees_limit = 3
        end

        let(:moderator) { Fabricate(:moderator) }
        let(:topic) { Fabricate(:topic, user: moderator) }
        let(:first_post) { Fabricate(:post, user: moderator, topic: topic) }
        let(:private_event) do
          Fabricate(:event, post: first_post, status: Event.statuses[:private])
        end

        before { sign_in(moderator) }

        it "doesn't invite a private group" do
          private_group = Fabricate(:group, visibility_level: Group.visibility_levels[:owners])

          params = { invitees: [{ "identifier" => private_group.name, "attendance" => "going" }] }
          post "/discourse-post-event/events/#{private_event.id}/bulk-invite.json", params: params

          expect(response.status).to eq(200)
          private_event.reload
          expect(private_event.raw_invitees).to be_nil
        end

        it "returns 200 when inviting a non-existent group" do
          params = {
            invitees: [{ "identifier" => "non-existent group name", "attendance" => "going" }],
          }
          post "/discourse-post-event/events/#{private_event.id}/bulk-invite.json", params: params

          expect(response.status).to eq(200)
        end

        it "doesn't invite a public group with private members" do
          public_group_with_private_members =
            Fabricate(
              :group,
              visibility_level: Group.visibility_levels[:public],
              members_visibility_level: Group.visibility_levels[:owners],
            )

          params = {
            invitees: [
              { "identifier" => public_group_with_private_members.name, "attendance" => "going" },
            ],
          }
          post "/discourse-post-event/events/#{private_event.id}/bulk-invite.json", params: params

          expect(response.status).to eq(200)
          private_event.reload
          expect(private_event.raw_invitees).to be_nil
        end

        it "doesn't invite a group whose members the actor can't see when the identifier is an array" do
          hidden_group =
            Fabricate(:group, members_visibility_level: Group.visibility_levels[:owners])
          hidden_group.add(Fabricate(:user))

          post "/discourse-post-event/events/#{private_event.id}/bulk-invite.json",
               params: {
                 invitees: [{ "identifier" => [hidden_group.name], "attendance" => "going" }],
               },
               as: :json

          expect(response.status).to eq(200)
          expect(private_event.reload.raw_invitees).to be_nil
          expect(DiscourseEvents::Events::Invitee.where(post_id: private_event.id)).to be_empty
        end
      end

      describe "bulk invite respects capacity" do
        before do
          SiteSetting.discourse_events_enabled = true
          SiteSetting.discourse_post_event_enabled = true
        end

        let(:user) { Fabricate(:user, admin: true, refresh_auto_groups: true) }
        let(:topic) { Fabricate(:topic, user: user) }
        let(:post1) { Fabricate(:post, user: user, topic: topic) }
        let!(:event) { Fabricate(:event, post: post1, max_attendees: 1) }

        it "skips creating going when full" do
          sign_in(user)
          user1 = Fabricate(:user)
          user2 = Fabricate(:user)

          expect_enqueued_with(
            job: :discourse_post_event_bulk_invite,
            args: {
              "event_id" => event.id,
              "invitees" => [
                { "identifier" => user1.username, "attendance" => "going" },
                { "identifier" => user2.username, "attendance" => "going" },
              ],
              "recurring" => false,
              "current_user_id" => user.id,
            },
          ) do
            post "/discourse-post-event/events/#{event.id}/bulk-invite.json",
                 params: {
                   invitees: [
                     { "identifier" => user1.username, "attendance" => "going" },
                     { "identifier" => user2.username, "attendance" => "going" },
                   ],
                 }
          end

          Jobs.run_immediately!
          event.reload
          expect(event.invitees.with_status(:going).count).to be <= 1
        end
      end

      context "when anonymous" do
        before do
          SiteSetting.discourse_events_enabled = true
          SiteSetting.discourse_post_event_enabled = true
        end

        fab!(:admin_user) { Fabricate(:user, admin: true, refresh_auto_groups: true) }
        fab!(:topic) { Fabricate(:topic, user: admin_user) }
        fab!(:post_1) { Fabricate(:post, user: admin_user, topic: topic) }
        fab!(:event) { Fabricate(:event, post: post_1) }

        it "requires login for bulk_invite" do
          post "/discourse-post-event/events/#{event.id}/bulk-invite.json",
               params: {
                 invitees: [{ "identifier" => "bob", "attendance" => "going" }],
               }
          expect(response.status).to eq(403)
        end
      end
    end
  end
end
