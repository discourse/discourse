# frozen_string_literal: true

require "rotp"
require "discourse_ip_info"

RSpec.describe UsersController do
  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:user1) do
    Fabricate(:user, username: "someusername", refresh_auto_groups: true, created_at: 6.minutes.ago)
  end
  fab!(:another_user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:invitee, :user)
  fab!(:inviter, :user)

  fab!(:admin)
  fab!(:moderator)
  fab!(:inactive_user)

  # Unfortunately, there are tests that depend on the user being created too
  # late for fab! to work.
  let(:user_deferred) { Fabricate(:user, refresh_auto_groups: true) }

  before { SiteSetting.hide_email_address_taken = false }

  describe "#feature_topic" do
    fab!(:topic)
    fab!(:other_topic, :topic)
    fab!(:private_message) { Fabricate(:private_message_topic, user: another_user) }
    fab!(:category, :category_with_definition)

    describe "site setting enabled" do
      before { SiteSetting.allow_featured_topic_on_user_profiles = true }

      it "requires the user to be logged in" do
        put "/u/#{user1.username}/feature-topic.json", params: { topic_id: topic.id }
        expect(response.status).to eq(403)
      end

      it "returns an error if the user tries to set for another user" do
        sign_in(user1)
        topic.update(user_id: another_user.id)
        put "/u/#{another_user.username}/feature-topic.json", params: { topic_id: topic.id }
        expect(response.status).to eq(403)
      end

      it "returns an error if the topic is a PM" do
        sign_in(another_user)
        put "/u/#{another_user.username}/feature-topic.json",
            params: {
              topic_id: private_message.id,
            }
        expect(response.status).to eq(403)
      end

      it "returns not found for missing and inaccessible topics" do
        sign_in(user1)

        put "/u/#{user1.username}/feature-topic.json", params: { topic_id: private_message.id }
        expect(response.status).to eq(404)
        expect(response.parsed_body["error_type"]).to eq("not_found")

        put "/u/#{user1.username}/feature-topic.json", params: { topic_id: Topic.maximum(:id) + 1 }
        expect(response.status).to eq(404)
        expect(response.parsed_body["error_type"]).to eq("not_found")
      end

      it "returns an error if the topic is not visible" do
        sign_in(user1)
        topic.update_status("visible", false, user1)
        put "/u/#{user1.username}/feature-topic.json", params: { topic_id: topic.id }
        expect(response.status).to eq(403)
      end

      it "returns an error if the user can see the topic's read-restricted category" do
        sign_in(user1)
        group = Fabricate(:group)
        group.add(user1)
        category.set_permissions(group => :readonly)
        category.save!
        topic.update(category_id: category.id)
        put "/u/#{user1.username}/feature-topic.json", params: { topic_id: topic.id }
        expect(response.status).to eq(403)
      end

      it "returns not found if the user cannot see the topic's category" do
        sign_in(user1)
        category.set_permissions(staff: :full)
        category.save!
        topic.update(category_id: category.id)
        put "/u/#{user1.username}/feature-topic.json", params: { topic_id: topic.id }
        expect(response.status).to eq(404)
        expect(response.parsed_body["error_type"]).to eq("not_found")
      end

      it "sets featured_topic correctly for user created topic" do
        sign_in(user1)
        topic.update(user_id: user1.id)
        put "/u/#{user1.username}/feature-topic.json", params: { topic_id: topic.id }
        expect(response.status).to eq(200)
        expect(user1.user_profile.featured_topic).to eq topic
      end

      it "sets featured_topic correctly for non-user-created topic" do
        sign_in(user1)
        put "/u/#{user1.username}/feature-topic.json", params: { topic_id: other_topic.id }
        expect(response.status).to eq(200)
        expect(user1.user_profile.featured_topic).to eq other_topic
      end

      describe "site setting disabled" do
        before { SiteSetting.allow_featured_topic_on_user_profiles = false }

        it "does not allow setting featured_topic for user_profiles" do
          sign_in(user1)
          topic.update(user_id: user1.id)
          put "/u/#{user1.username}/feature-topic.json", params: { topic_id: topic.id }
          expect(response.status).to eq(403)
        end
      end
    end
  end

  describe "#clear_featured_topic" do
    fab!(:topic)

    it "requires the user to be logged in" do
      put "/u/#{user1.username}/clear-featured-topic.json"
      expect(response.status).to eq(403)
    end

    it "returns an error if the current user does not have access" do
      sign_in(user1)
      topic.update(user_id: another_user.id)
      put "/u/#{another_user.username}/clear-featured-topic.json"
      expect(response.status).to eq(403)
    end

    it "clears the user_profiles featured_topic correctly" do
      sign_in(user1)
      topic.update(user: user1)
      put "/u/#{user1.username}/clear-featured-topic.json"
      expect(response.status).to eq(200)
      expect(user1.user_profile.featured_topic).to eq nil
    end
  end

  describe "#bookmarks" do
    before do
      register_test_bookmarkable
      TopicUser.change(user1.id, bookmark1.bookmarkable.topic_id, total_msecs_viewed: 1)
      TopicUser.change(user1.id, bookmark2.bookmarkable_id, total_msecs_viewed: 1)
      bookmark3
    end

    after { DiscoursePluginRegistry.reset! }

    fab!(:topic)
    fab!(:post)
    fab!(:topic_post) { Fabricate(:post, topic: topic) }
    fab!(:bookmark1) { Fabricate(:bookmark, user: user1, bookmarkable: post) }
    fab!(:bookmark2) { Fabricate(:bookmark, user: user1, bookmarkable: topic) }
    fab!(:bookmark4, :bookmark)
    let(:bookmark3) { Fabricate(:bookmark, user: user1, bookmarkable: Fabricate(:user)) }

    it "returns a list of serialized bookmarks for the user" do
      sign_in(user1)
      get "/u/#{user1.username}/bookmarks.json"
      expect(response.status).to eq(200)
      expect(
        response.parsed_body["user_bookmark_list"]["bookmarks"].map { |b| b["id"] },
      ).to match_array([bookmark1.id, bookmark2.id, bookmark3.id])
    end

    it "returns a list of serialized bookmarks for the user including custom registered bookmarkables" do
      sign_in(user1)
      bookmark3.bookmarkable.user_profile.update!(bio_raw: "<p>Something cooked</p>")
      bookmark3.bookmarkable.user_profile.rebake!
      get "/u/#{user1.username}/bookmarks.json"
      expect(response.status).to eq(200)
      response_bookmarks = response.parsed_body["user_bookmark_list"]["bookmarks"]
      expect(response_bookmarks.map { |b| b["id"] }).to match_array(
        [bookmark1.id, bookmark2.id, bookmark3.id],
      )
      expect(response_bookmarks.find { |b| b["id"] == bookmark3.id }["excerpt"]).to eq(
        "Something cooked",
      )
    end

    it "returns an .ics file of bookmark reminders for the user in date order" do
      bookmark1.update!(name: nil, reminder_at: 1.day.from_now)
      bookmark2.update!(name: "Some bookmark note", reminder_at: 1.week.from_now)
      bookmark3.update!(name: nil, reminder_at: 2.weeks.from_now)

      sign_in(user1)
      get "/u/#{user1.username}/bookmarks.ics"
      expect(response.status).to eq(200)
      calendar_name =
        I18n.t("calendar_subscriptions.bookmarks_feed_name", site_title: SiteSetting.title)
      expect(response.body).to eq(<<~ICS)
        BEGIN:VCALENDAR
        VERSION:2.0
        PRODID:-//Discourse//#{Discourse.current_hostname}//#{Discourse.full_version}//EN
        X-WR-CALNAME:#{IcalEncoder.encode(calendar_name)}
        BEGIN:VEVENT
        UID:bookmark_reminder_##{bookmark1.id}@#{Discourse.current_hostname}
        DTSTAMP:#{bookmark1.updated_at.strftime(I18n.t("datetime_formats.formats.calendar_ics"))}
        DTSTART:#{bookmark1.reminder_at_ics}
        DTEND:#{bookmark1.reminder_at_ics(offset: 1.hour)}
        SUMMARY:#{bookmark1.bookmarkable.topic.title}
        DESCRIPTION:#{bookmark1.bookmarkable.full_url}
        URL:#{bookmark1.bookmarkable.full_url}
        END:VEVENT
        BEGIN:VEVENT
        UID:bookmark_reminder_##{bookmark2.id}@#{Discourse.current_hostname}
        DTSTAMP:#{bookmark2.updated_at.strftime(I18n.t("datetime_formats.formats.calendar_ics"))}
        DTSTART:#{bookmark2.reminder_at_ics}
        DTEND:#{bookmark2.reminder_at_ics(offset: 1.hour)}
        SUMMARY:Some bookmark note
        DESCRIPTION:#{bookmark2.bookmarkable.url}
        URL:#{bookmark2.bookmarkable.url}
        END:VEVENT
        BEGIN:VEVENT
        UID:bookmark_reminder_##{bookmark3.id}@#{Discourse.current_hostname}
        DTSTAMP:#{bookmark3.updated_at.strftime(I18n.t("datetime_formats.formats.calendar_ics"))}
        DTSTART:#{bookmark3.reminder_at_ics}
        DTEND:#{bookmark3.reminder_at_ics(offset: 1.hour)}
        SUMMARY:#{bookmark3.bookmarkable.username}
        DESCRIPTION:#{Discourse.base_url}/u/#{bookmark3.bookmarkable.username}
        URL:#{Discourse.base_url}/u/#{bookmark3.bookmarkable.username}
        END:VEVENT
        END:VCALENDAR
      ICS
    end

    it "excludes bookmark reminders for topics the user cannot see from .ics feed" do
      Bookmark.where(user: user1).destroy_all
      private_category = Fabricate(:private_category, group: Fabricate(:group))
      private_topic = Fabricate(:topic_with_op, category: private_category)
      Fabricate(
        :bookmark,
        name: nil,
        user: user1,
        bookmarkable: private_topic,
        reminder_at: 1.day.from_now,
      )

      sign_in(user1)
      get "/u/#{user1.username}/bookmarks.ics"

      expect(response.status).to eq(200)
      calendar_name =
        I18n.t("calendar_subscriptions.bookmarks_feed_name", site_title: SiteSetting.title)
      expect(response.body).to eq(<<~ICS)
        BEGIN:VCALENDAR
        VERSION:2.0
        PRODID:-//Discourse//#{Discourse.current_hostname}//#{Discourse.full_version}//EN
        X-WR-CALNAME:#{IcalEncoder.encode(calendar_name)}
        END:VCALENDAR
      ICS
    end

    it "excludes bookmark reminders older than 3 months from .ics feed" do
      bookmark1.update_columns(name: nil, reminder_at: 4.months.ago)
      bookmark2.update!(name: "Recent reminder", reminder_at: 1.day.from_now)
      bookmark3.update_columns(name: nil, reminder_at: 2.months.ago)

      sign_in(user1)
      get "/u/#{user1.username}/bookmarks.ics"
      expect(response.status).to eq(200)

      body = response.body
      expect(body).not_to include("bookmark_reminder_##{bookmark1.id}")
      expect(body).to include("bookmark_reminder_##{bookmark2.id}")
      expect(body).to include("bookmark_reminder_##{bookmark3.id}")
    end

    it "does not HTML-encode special characters in .ics feed" do
      bookmark1.update!(name: "Tom & Jerry", reminder_at: 1.day.from_now)

      sign_in(user1)
      get "/u/#{user1.username}/bookmarks.ics"

      expect(response.status).to eq(200)
      body = response.body
      expect(body).not_to include("&amp;")
      expect(body).to include("SUMMARY:Tom & Jerry")
    end

    it "preserves URI delimiters in .ics feed URL fields" do
      bookmark2.bookmarkable.update_column(:slug, "bookmark,url;with-delimiters")
      bookmark2.update!(name: "Reminder, with; delimiters", reminder_at: 1.day.from_now)

      sign_in(user1)
      get "/u/#{user1.username}/bookmarks.ics"

      expect(response.status).to eq(200)
      bookmarkable_url = bookmark2.bookmarkable.url
      expect(response.body).to include("SUMMARY:Reminder\\, with\\; delimiters")
      expect(response.body).to include("DESCRIPTION:#{IcalEncoder.encode(bookmarkable_url)}")
      expect(response.body).to include("URL:#{bookmarkable_url}")
    end

    it "does not show another user's bookmarks" do
      sign_in(Fabricate(:user))
      get "/u/#{bookmark3.user.username}/bookmarks.json"
      expect(response.status).to eq(403)
    end

    it "does not allow moderators to view another user's private bookmarks" do
      private_post =
        Fabricate(:private_message_post, user: user1, raw: "Private bookmarked message content")
      TopicUser.change(user1.id, private_post.topic, total_msecs_viewed: 1)
      private_bookmark =
        Fabricate(:bookmark, user: user1, bookmarkable: private_post, name: "Private bookmark note")

      sign_in(moderator)
      get "/u/#{user1.username}/bookmarks.json"

      aggregate_failures do
        expect(response.status).to eq(403)
        expect(response.body).not_to include(private_bookmark.name)
        expect(response.body).not_to include(private_post.raw)
      end
    end

    it "shows a helpful message if no bookmarks are found" do
      bookmark1.destroy
      bookmark2.destroy
      bookmark3.destroy
      sign_in(user1)
      get "/u/#{user1.username}/bookmarks.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["bookmarks"]).to eq([])
    end

    it "shows a helpful message if no bookmarks are found for the search" do
      sign_in(user1)
      get "/u/#{user1.username}/bookmarks.json", params: { q: "badsearch" }
      expect(response.status).to eq(200)
      expect(response.parsed_body["bookmarks"]).to eq([])
    end

    describe "when limit params is invalid" do
      before { sign_in(user1) }

      include_examples "invalid limit params",
                       "/u/someusername/bookmarks.json",
                       described_class::BOOKMARKS_LIMIT
    end

    describe "when a notification topic has localizations" do
      fab!(:jap_user) { Fabricate(:user, locale: "ja") }
      fab!(:topic_localization_es) do
        Fabricate(:topic_localization, topic:, locale: "es", fancy_title: "Hola Mundo")
      end
      fab!(:topic_localization_ja) do
        Fabricate(:topic_localization, topic:, locale: "ja", fancy_title: "こんにちは世界")
      end

      before do
        topic.update(locale: "en")
        user1.update(locale: "ja")
      end

      it "displays the localized fancy title in the user's locale when content_localization_enabled enabled" do
        SiteSetting.content_localization_enabled = true
        SiteSetting.allowed_user_locales = "all"
        sign_in(user1)

        get "/u/#{user1.username}/bookmarks.json"
        expect(response.status).to eq(200)
        response_bookmarks = response.parsed_body["user_bookmark_list"]["bookmarks"]
        expect(response_bookmarks.map { |b| b["fancy_title"] }).to include(
          topic_localization_ja.fancy_title,
        )
      end

      it "does not display the localized fancy title in the user's locale when content_localization_enabled disabled" do
        SiteSetting.content_localization_enabled = false
        SiteSetting.allowed_user_locales = "all"
        sign_in(user1)

        get "/u/#{user1.username}/bookmarks.json"
        expect(response.status).to eq(200)
        response_bookmarks = response.parsed_body["user_bookmark_list"]["bookmarks"]
        expect(response_bookmarks.map { |b| b["fancy_title"] }).to include(topic.fancy_title)
      end
    end
  end

  describe "#bookmarks excerpts" do
    fab!(:user)
    fab!(:topic) { Fabricate(:topic, user: user) }
    fab!(:topic_post) { Fabricate(:post, topic: topic) }
    fab!(:bookmark) { Fabricate(:bookmark, name: "Test", user: user, bookmarkable: topic) }

    it "uses the first post of the topic for the bookmarks excerpt" do
      TopicUser.change(
        user.id,
        bookmark.bookmarkable.id,
        { last_read_post_number: topic_post.post_number },
      )

      sign_in(user)

      get "/u/#{user.username}/bookmarks.json"
      expect(response.status).to eq(200)
      bookmark_list = response.parsed_body["user_bookmark_list"]["bookmarks"]
      expected_excerpt = PrettyText.excerpt(topic.first_post.cooked, 300, keep_emoji_images: true)
      expect(bookmark_list.first["excerpt"]).to eq(expected_excerpt)
    end

    it "does not expose excerpts for hidden post bookmarks the user cannot see" do
      hidden_post_raw = "hidden post bookmark secret " * 20
      hidden_post = Fabricate(:post, raw: hidden_post_raw)
      hidden_post_bookmark = Fabricate(:bookmark, user: user, bookmarkable: hidden_post)

      TopicUser.change(user.id, hidden_post.topic_id, total_msecs_viewed: 1)
      hidden_post.update!(hidden: true)
      TopicUser.change(user.id, topic.id, total_msecs_viewed: 1)

      sign_in(user)

      get "/u/#{user.username}/bookmarks.json"
      expect(response.status).to eq(200)
      bookmark_list = response.parsed_body.fetch("user_bookmark_list").fetch("bookmarks")
      expect(bookmark_list.pluck("id")).to contain_exactly(bookmark.id)
      expect(hidden_post_bookmark.reload).to be_persisted
      expect(response.body).not_to include(hidden_post.raw)
    end

    it "prevents hidden first posts from being listed or searched" do
      SearchIndexer.enable
      hidden_topic =
        Fabricate(:topic, title: "Hidden topic bookmark secret title", user: Fabricate(:user))
      hidden_first_post =
        Fabricate(
          :post,
          topic: hidden_topic,
          user: hidden_topic.user,
          raw: "hidden topic bookmark secret body",
        )
      hidden_topic_bookmark = Fabricate(:bookmark, user: user, bookmarkable: hidden_topic)

      sign_in(user)
      hidden_first_post.update!(hidden: true)

      get "/u/#{user.username}/bookmarks.json"
      expect(response.status).to eq(200)
      bookmark_list = response.parsed_body.dig("user_bookmark_list", "bookmarks") || []
      expect(bookmark_list.map { |bookmark_response| bookmark_response["id"] }).not_to include(
        hidden_topic_bookmark.id,
      )
      expect(response.body).not_to include(hidden_topic.title)

      get "/u/#{user.username}/bookmarks.json", params: { q: "hidden topic bookmark secret body" }
      expect(response.status).to eq(200)
      bookmark_list = response.parsed_body.dig("user_bookmark_list", "bookmarks") || []
      expect(bookmark_list.map { |bookmark_response| bookmark_response["id"] }).not_to include(
        hidden_topic_bookmark.id,
      )
    end

    describe "bookmarkable_url" do
      context "with the link_to_first_unread_post option" do
        it "is a full topic URL to the first unread post in the topic when the option is set" do
          TopicUser.change(
            user.id,
            bookmark.bookmarkable.id,
            { last_read_post_number: topic_post.post_number },
          )

          sign_in(user)

          get "/u/#{user.username}/user-menu-bookmarks.json"
          expect(response.status).to eq(200)
          bookmark_list = response.parsed_body["bookmarks"]

          expect(bookmark_list.first["bookmarkable_url"]).to end_with(
            "/t/#{topic.slug}/#{topic.id}/#{topic_post.post_number + 1}",
          )
        end

        it "is a full topic URL to the first post in the topic when the option isn't set" do
          TopicUser.change(
            user.id,
            bookmark.bookmarkable.id,
            { last_read_post_number: topic_post.post_number },
          )

          sign_in(user)

          get "/u/#{user.username}/bookmarks.json"
          expect(response.status).to eq(200)
          bookmark_list = response.parsed_body["user_bookmark_list"]["bookmarks"]

          expect(bookmark_list.first["bookmarkable_url"]).to end_with(
            "/t/#{topic.slug}/#{topic.id}",
          )
        end
      end
    end
  end

  describe "#private_message_topic_tracking_state" do
    fab!(:user_2) { Fabricate(:user, refresh_auto_groups: true) }

    fab!(:private_message) do
      create_post(
        user: user1,
        target_usernames: [user_2.username],
        archetype: Archetype.private_message,
      ).topic
    end

    it "requires login" do
      get "/u/#{user1.username}/private-message-topic-tracking-state.json"
      expect(response.status).to eq(403)
      expect(response.parsed_body["error_type"]).to eq("not_logged_in")
    end

    context "when logged in" do
      before { sign_in(user_2) }

      it "does not allow an unauthorized user to access the state of another user" do
        get "/u/#{user1.username}/private-message-topic-tracking-state.json"

        expect(response.status).to eq(403)
      end

      it "returns the right response" do
        get "/u/#{user_2.username}/private-message-topic-tracking-state.json"

        expect(response.status).to eq(200)

        topic_state = response.parsed_body.first

        expect(topic_state["topic_id"]).to eq(private_message.id)
        expect(topic_state["highest_post_number"]).to eq(1)
        expect(topic_state["last_read_post_number"]).to eq(nil)
        expect(topic_state["notification_level"]).to eq(NotificationLevels.all[:watching])
        expect(topic_state["group_ids"]).to eq([])
      end
    end
  end

  describe "#reset_recent_searches" do
    it "does nothing for anon" do
      delete "/u/recent-searches.json"
      expect(response.status).to eq(403)
    end

    it "works for logged in user" do
      freeze_time
      sign_in(user1)
      delete "/u/recent-searches.json"

      expect(response.status).to eq(200)
      user1.reload
      expect(user1.user_option.oldest_search_log_date).to be_within(5.seconds).of(1.second.ago)
    end
  end

  describe "#recent_searches" do
    it "does nothing for anon" do
      get "/u/recent-searches.json"
      expect(response.status).to eq(403)
    end

    it "works for logged in user" do
      freeze_time
      sign_in(user1)
      SiteSetting.log_search_queries = true
      user1.user_option.update!(oldest_search_log_date: nil)

      get "/u/recent-searches.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["recent_searches"]).to eq([])

      SearchLog.create!(
        term: "old one",
        user_id: user1.id,
        search_type: 1,
        ip_address: "192.168.0.1",
        created_at: 5.minutes.ago,
      )
      SearchLog.create!(
        term: "also old",
        user_id: user1.id,
        search_type: 1,
        ip_address: "192.168.0.1",
        created_at: 15.minutes.ago,
      )

      get "/u/recent-searches.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["recent_searches"]).to eq(["old one", "also old"])

      user1.user_option.update!(oldest_search_log_date: 20.minutes.ago)

      get "/u/recent-searches.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["recent_searches"]).to eq(["old one", "also old"])

      user1.user_option.update!(oldest_search_log_date: 10.seconds.ago)

      get "/u/recent-searches.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["recent_searches"]).to eq([])

      SearchLog.create!(
        term: "new search",
        user_id: user1.id,
        search_type: 1,
        ip_address: "192.168.0.1",
        created_at: 2.seconds.ago,
      )

      get "/u/recent-searches.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["recent_searches"]).to eq(["new search"])
    end

    it "shows an error message when log_search_queries are off" do
      sign_in(user1)
      SiteSetting.log_search_queries = false

      get "/u/recent-searches.json"

      expect(response.status).to eq(403)
      expect(response.parsed_body["error"]).to eq(I18n.t("user_activity.no_log_search_queries"))
    end
  end

  describe "#user_menu_bookmarks" do
    fab!(:post)
    fab!(:topic) { Fabricate(:post).topic }
    fab!(:bookmark_with_reminder) { Fabricate(:bookmark, user: user, bookmarkable: post) }
    fab!(:bookmark_without_reminder) { Fabricate(:bookmark, user: user, bookmarkable: topic) }

    before do
      TopicUser.change(user.id, post.topic.id, total_msecs_viewed: 1)
      TopicUser.change(user.id, topic.id, total_msecs_viewed: 1)
      BookmarkReminderNotificationHandler.new(bookmark_with_reminder).send_notification
    end

    context "when logged out" do
      it "responds with 404" do
        get "/u/#{user.username}/user-menu-bookmarks"
        expect(response.status).to eq(404)
      end
    end

    context "when logged in" do
      before { sign_in(user) }

      it "responds with 403 when requesting bookmarks list of another user" do
        get "/u/#{user1.username}/user-menu-bookmarks"
        expect(response.status).to eq(403)
      end

      it "sends an array of unread bookmark_reminder notifications" do
        bookmark_with_reminder2 = Fabricate(:bookmark, user: user, bookmarkable: Fabricate(:post))
        TopicUser.change(user.id, bookmark_with_reminder2.bookmarkable.topic, total_msecs_viewed: 1)
        BookmarkReminderNotificationHandler.new(bookmark_with_reminder2).send_notification

        user
          .notifications
          .where(notification_type: Notification.types[:bookmark_reminder])
          .where("data::json ->> 'bookmark_id' = ?", bookmark_with_reminder2.id.to_s)
          .first
          .update!(read: true)

        get "/u/#{user.username}/user-menu-bookmarks"
        expect(response.status).to eq(200)

        notifications = response.parsed_body["notifications"]
        expect(notifications.size).to eq(1)
        expect(notifications.first["data"]["bookmark_id"]).to eq(bookmark_with_reminder.id)
      end

      it "responds with an array of bookmarks that are not associated with any of the unread bookmark_reminder notifications" do
        get "/u/#{user.username}/user-menu-bookmarks"
        expect(response.status).to eq(200)

        bookmarks = response.parsed_body["bookmarks"]
        expect(bookmarks.size).to eq(1)
        expect(bookmarks.first["id"]).to eq(bookmark_without_reminder.id)

        bookmark_reminder =
          user
            .notifications
            .where(notification_type: Notification.types[:bookmark_reminder])
            .where("data::json ->> 'bookmark_id' = ?", bookmark_with_reminder.id.to_s)
            .first

        bookmark_reminder.update!(read: true)
        get "/u/#{user.username}/user-menu-bookmarks"
        expect(response.status).to eq(200)

        bookmarks = response.parsed_body["bookmarks"]
        expect(bookmarks.map { |bookmark| bookmark["id"] }).to contain_exactly(
          bookmark_with_reminder.id,
          bookmark_without_reminder.id,
        )

        data = bookmark_reminder.data_hash
        data.delete(:bookmark_id)
        bookmark_reminder.update!(data: data.to_json, read: false)

        get "/u/#{user.username}/user-menu-bookmarks"
        expect(response.status).to eq(200)

        notifications = response.parsed_body["notifications"]
        expect(notifications.size).to eq(1)

        bookmarks = response.parsed_body["bookmarks"]
        expect(bookmarks.map { |bookmark| bookmark["id"] }).to contain_exactly(
          bookmark_with_reminder.id,
          bookmark_without_reminder.id,
        )
      end

      it "fills up the remaining of the USER_MENU_LIST_LIMIT limit with bookmarks" do
        bookmark2 = Fabricate(:bookmark, user: user, bookmarkable: Fabricate(:post, topic: topic))

        stub_const(UsersController, "USER_MENU_LIST_LIMIT", 2) do
          get "/u/#{user.username}/user-menu-bookmarks"
        end
        expect(response.status).to eq(200)

        notifications = response.parsed_body["notifications"]
        expect(notifications.size).to eq(1)

        bookmarks = response.parsed_body["bookmarks"]
        expect(bookmarks.size).to eq(1)

        stub_const(UsersController, "USER_MENU_LIST_LIMIT", 3) do
          get "/u/#{user.username}/user-menu-bookmarks"
        end
        expect(response.status).to eq(200)

        notifications = response.parsed_body["notifications"]
        expect(notifications.size).to eq(1)

        bookmarks = response.parsed_body["bookmarks"]
        expect(bookmarks.size).to eq(2)

        BookmarkReminderNotificationHandler.new(bookmark2).send_notification

        stub_const(UsersController, "USER_MENU_LIST_LIMIT", 3) do
          get "/u/#{user.username}/user-menu-bookmarks"
        end
        expect(response.status).to eq(200)

        notifications = response.parsed_body["notifications"]
        expect(notifications.size).to eq(2)

        bookmarks = response.parsed_body["bookmarks"]
        expect(bookmarks.size).to eq(1)
      end

      it "does not return any unread notifications for bookmarks that the user no longer has access to" do
        bookmark_with_reminder2 = Fabricate(:bookmark, user: user, bookmarkable: Fabricate(:post))
        TopicUser.change(user.id, bookmark_with_reminder2.bookmarkable.topic, total_msecs_viewed: 1)
        BookmarkReminderNotificationHandler.new(bookmark_with_reminder2).send_notification

        bookmark_with_reminder2.bookmarkable.topic.update!(
          archetype: Archetype.private_message,
          category: nil,
        )

        get "/u/#{user.username}/user-menu-bookmarks"
        expect(response.status).to eq(200)

        notifications = response.parsed_body["notifications"]
        expect(notifications.size).to eq(1)
        expect(notifications.first["data"]["bookmark_id"]).to eq(bookmark_with_reminder.id)
      end

      it "doesn't show unread notifications when the bookmark has been deleted" do
        bookmark_with_reminder.destroy!

        get "/u/#{user.username}/user-menu-bookmarks"
        expect(response.status).to eq(200)

        notifications = response.parsed_body["notifications"]
        expect(notifications.size).to eq(0)
      end

      it "does not show unread notifications if the bookmark has been deleted if they only have the bookmark_id data" do
        notif =
          Notification.find_by(
            topic: bookmark_with_reminder.bookmarkable.topic,
            post_number: bookmark_with_reminder.bookmarkable.post_number,
          )
        new_data = notif.data_hash
        new_data.delete(:bookmarkable_type)
        new_data.delete(:bookmarkable_id)
        notif.update!(data: JSON.dump(new_data))

        bookmark_with_reminder.destroy!

        get "/u/#{user.username}/user-menu-bookmarks"
        expect(response.status).to eq(200)

        notifications = response.parsed_body["notifications"]
        expect(notifications.size).to eq(0)
      end

      context "with `show_user_menu_avatars` setting enabled" do
        before { SiteSetting.show_user_menu_avatars = true }

        it "serializes acting_user_avatar into notifications" do
          get "/u/#{user.username}/user-menu-bookmarks"
          expect(response.status).to eq(200)

          first_notification = response.parsed_body["notifications"].first
          expect(first_notification["acting_user_avatar_template"]).to be_present
        end
      end
    end
  end

  describe "#user_menu_messages" do
    fab!(:group1) { Fabricate(:group, has_messages: true, users: [user]) }
    fab!(:group2) { Fabricate(:group, has_messages: true, users: [user, user1]) }
    fab!(:group3) { Fabricate(:group, has_messages: true, users: [user1]) }

    fab!(:message_without_notification) { Fabricate(:private_message_post, recipient: user).topic }
    fab!(:message_with_read_notification) do
      Fabricate(:private_message_post, recipient: user).topic
    end
    fab!(:message_with_unread_notification) do
      Fabricate(:private_message_post, recipient: user).topic
    end
    fab!(:archived_message) { Fabricate(:private_message_post, recipient: user).topic }

    fab!(:group_message1) { Fabricate(:group_private_message_post, recipients: group1).topic }
    fab!(:group_message2) { Fabricate(:group_private_message_post, recipients: group2).topic }
    fab!(:group_message3) { Fabricate(:group_private_message_post, recipients: group3).topic }

    fab!(:archived_group_message1) do
      Fabricate(:group_private_message_post, recipients: group1).topic
    end
    fab!(:archived_group_message2) do
      Fabricate(:group_private_message_post, recipients: group2).topic
    end

    fab!(:user1_message_without_notification) do
      Fabricate(:private_message_post, recipient: user1).topic
    end
    fab!(:user1_message_with_read_notification) do
      Fabricate(:private_message_post, recipient: user1).topic
    end
    fab!(:user1_message_with_unread_notification) do
      Fabricate(:private_message_post, recipient: user1).topic
    end
    fab!(:user1_archived_message) { Fabricate(:private_message_post, recipient: user1).topic }

    fab!(:unread_pm_notification) do
      Fabricate(
        :private_message_notification,
        read: false,
        user: user,
        topic: message_with_unread_notification,
        created_at: 4.minutes.ago,
      )
    end
    fab!(:read_pm_notification) do
      Fabricate(
        :private_message_notification,
        read: true,
        user: user,
        topic: message_with_read_notification,
      )
    end

    fab!(:unread_group_message_summary_notification) do
      Fabricate(
        :notification,
        read: false,
        user: user,
        notification_type: Notification.types[:group_message_summary],
        data: { group_id: group1.id }.to_json,
        created_at: 2.minutes.ago,
      )
    end

    fab!(:read_group_message_summary_notification) do
      Fabricate(
        :notification,
        read: true,
        user: user,
        notification_type: Notification.types[:group_message_summary],
        data: { group_id: group1.id }.to_json,
        created_at: 1.minute.ago,
      )
    end

    fab!(:user1_unread_pm_notification) do
      Fabricate(
        :private_message_notification,
        read: false,
        user: user1,
        topic: user1_message_with_unread_notification,
      )
    end
    fab!(:user1_read_pm_notification) do
      Fabricate(
        :private_message_notification,
        read: true,
        user: user1,
        topic: user1_message_with_read_notification,
      )
    end

    fab!(:user1_unread_group_message_summary_notification) do
      Fabricate(
        :notification,
        read: false,
        user: user1,
        notification_type: Notification.types[:group_message_summary],
      )
    end
    fab!(:user1_read_group_message_summary_notification) do
      Fabricate(
        :notification,
        read: true,
        user: user1,
        notification_type: Notification.types[:group_message_summary],
      )
    end

    before do
      UserArchivedMessage.archive!(user.id, archived_message)
      UserArchivedMessage.archive!(user1.id, user1_archived_message)
      GroupArchivedMessage.archive!(group1.id, archived_group_message1)
      GroupArchivedMessage.archive!(group2.id, archived_group_message2)
    end

    context "when logged out" do
      it "responds with 404" do
        get "/u/#{user.username}/user-menu-private-messages"
        expect(response.status).to eq(404)
      end
    end

    context "when logged in" do
      before { sign_in(user) }

      it "responds with 403 when requesting messages list of another user" do
        get "/u/#{user1.username}/user-menu-private-messages"
        expect(response.status).to eq(403)
      end

      it "responds with 403 if personal_message_enabled_groups does not include the user and the user isn't staff" do
        SiteSetting.personal_message_enabled_groups = Group::AUTO_GROUPS[:trust_level_4]
        user.update(trust_level: 1)
        get "/u/#{user.username}/user-menu-private-messages"
        expect(response.status).to eq(403)
      end

      it "sends an array of unread private_message notifications" do
        get "/u/#{user.username}/user-menu-private-messages"
        expect(response.status).to eq(200)

        unread_notifications = response.parsed_body["unread_notifications"]
        expect(unread_notifications.map { |notification| notification["id"] }).to eq(
          [unread_pm_notification.id, unread_group_message_summary_notification.id],
        )
      end

      context "with notifications for inaccessible private messages" do
        fab!(:sender, :coding_horror)

        fab!(:forbidden_pm) do
          Fabricate(
            :private_message_topic,
            title: "Confidential Acquisition Plan",
            user: sender,
            recipient: user,
          )
        end

        fab!(:forbidden_post) { Fabricate(:post, topic: forbidden_pm, user: sender) }

        fab!(:forbidden_pm_notification) do
          Fabricate(
            :private_message_notification,
            read: false,
            user: user,
            topic: forbidden_pm,
            post: forbidden_post,
            created_at: 3.minutes.ago,
          )
        end

        before { TopicAllowedUser.where(topic: forbidden_pm, user: user).delete_all }

        it "does not disclose titles of PMs the user can no longer access" do
          get "/u/#{user.username}/user-menu-private-messages"

          expect(response.status).to eq(200)
          expect(response.body).not_to include(forbidden_pm.title)
          expect(
            response.parsed_body["unread_notifications"].map { |notification| notification["id"] },
          ).to contain_exactly(
            unread_pm_notification.id,
            unread_group_message_summary_notification.id,
          )
        end
      end

      it "looks up acting users of unread and read notifications at once" do
        SiteSetting.show_user_menu_avatars = true

        queries = track_sql_queries { get "/u/#{user.username}/user-menu-private-messages" }
        expect(response.status).to eq(200)
        expect(queries.grep(/username_lower/).size).to eq(1)
      end

      it "sends an array of read group_message_summary notifications" do
        read_group_message_summary_notification2 =
          Fabricate(
            :notification,
            read: true,
            user: user,
            notification_type: Notification.types[:group_message_summary],
            data: { group_id: group1.id }.to_json,
            created_at: 5.minutes.ago,
          )
        get "/u/#{user.username}/user-menu-private-messages"
        expect(response.status).to eq(200)

        read_notifications = response.parsed_body["read_notifications"]
        expect(read_notifications.map { |notification| notification["id"] }).to eq(
          [read_group_message_summary_notification.id, read_group_message_summary_notification2.id],
        )
      end

      it "responds with an array of personal messages and user watching group messages that are not associated with any of the unread private_message notifications" do
        group_message1.update!(bumped_at: 1.minute.ago)
        message_without_notification.update!(bumped_at: 3.minutes.ago)
        group_message2.update!(bumped_at: 6.minutes.ago)
        message_with_read_notification.update!(bumped_at: 10.minutes.ago)
        read_group_message_summary_notification.destroy!

        TopicUser.create!(
          user: user,
          topic: group_message1,
          notification_level: TopicUser.notification_levels[:watching],
        )
        TopicUser.create!(
          user: user,
          topic: group_message2,
          notification_level: TopicUser.notification_levels[:regular],
        )

        get "/u/#{user.username}/user-menu-private-messages"
        expect(response.status).to eq(200)

        topics = response.parsed_body["topics"]

        expect(topics.map { |topic| topic["id"] }).to eq(
          [group_message1.id, message_without_notification.id, message_with_read_notification.id],
        )
      end

      it "includes the last poster of each message without loading posts" do
        queries = track_sql_queries { get "/u/#{user.username}/user-menu-private-messages" }
        expect(response.status).to eq(200)
        expect(queries.grep(/SELECT "posts"\./)).to be_empty

        topic =
          response.parsed_body["topics"].find { |t| t["id"] == message_without_notification.id }
        expect(topic["last_poster"]["id"]).to eq(message_without_notification.last_post_user_id)
      end

      it "fills up the remaining of the USER_MENU_LIST_LIMIT limit with PM topics" do
        stub_const(UsersController, "USER_MENU_LIST_LIMIT", 3) do
          get "/u/#{user.username}/user-menu-private-messages"
        end
        expect(response.status).to eq(200)
        unread_notifications = response.parsed_body["unread_notifications"]
        expect(unread_notifications.size).to eq(2)

        topics = response.parsed_body["topics"]
        read_notifications = response.parsed_body["read_notifications"]
        expect(topics.size).to eq(1)
        expect(read_notifications.size).to eq(1)

        message2 = Fabricate(:private_message_post, recipient: user).topic
        Fabricate(:private_message_notification, read: false, user: user, topic: message2)

        stub_const(UsersController, "USER_MENU_LIST_LIMIT", 2) do
          get "/u/#{user.username}/user-menu-private-messages"
        end
        expect(response.status).to eq(200)
        unread_notifications = response.parsed_body["unread_notifications"]
        expect(unread_notifications.size).to eq(2)

        topics = response.parsed_body["topics"]
        read_notifications = response.parsed_body["read_notifications"]
        expect(topics.size).to eq(0)
        expect(read_notifications.size).to eq(0)
      end
    end
  end

  describe "#staff_info" do
    context "when logged out" do
      it "responds with 403" do
        get "/u/#{user.username}/staff-info.json"
        expect(response.status).to eq(403)
      end
    end

    context "when logged in" do
      before do
        Fabricate(:user_history, action: UserHistory.actions[:silence_user], target_user: user)
        Fabricate(:user_history, action: UserHistory.actions[:suspend_user], target_user: user)
        Fabricate(:reviewable_flagged_post, target_created_by: user)
      end

      it "responds with 403 for normal users" do
        sign_in(user)
        get "/u/#{user.username}/staff-info.json"
        expect(response.status).to eq(403)
      end

      it "responds with 200 for moderators" do
        sign_in(moderator)

        get "/u/#{user.username}/staff-info.json"
        expect(response.status).to eq(200)
      end

      it "responds with 200 for admins" do
        sign_in(admin)

        get "/u/#{user.username}/staff-info.json"
        expect(response.status).to eq(200)
      end

      it "delegates work to `User`" do
        user_instance = mock
        UsersController.any_instance.stubs(:fetch_user_from_params).returns(user_instance)

        result = {}

        %i[
          number_of_deleted_posts
          number_of_flags
          number_of_flags_given
          number_of_silencings
          number_of_suspensions
          warnings_received_count
          number_of_rejected_posts
          can_remove_password?
        ].each do |info|
          user_instance.expects(info).returns(user.public_send(info))
          result[info.to_s.delete_suffix("?")] = user.public_send(info)
        end

        sign_in(admin)

        get "/u/#{user.username}/staff-info.json"
        expect(response.parsed_body).to eq(result)
      end
    end
  end
end
