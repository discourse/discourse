# frozen_string_literal: true

module PageObjects
  module Components
    class UserMenu < PageObjects::Components::Base
      def open
        find(".header-dropdown-toggle.current-user").click
        has_css?(".user-menu")
        self
      end

      def press_key(key)
        find(".user-menu-tab:focus").send_keys(key)
        self
      end

      def has_focused_tab?(id)
        page.has_css?("#user-menu-button-#{id}:focus")
      end

      def has_selected_tab?(id)
        page.has_css?("#user-menu-button-#{id}[aria-selected='true']")
      end

      def click_replies_notifications_tab
        click_link("user-menu-button-replies")
        has_css?("#quick-access-replies")
        self
      end

      def click_mentions_notifications_tab
        click_link("user-menu-button-mentions")
        has_css?("#quick-access-mentions")
        self
      end

      def click_bookmarks_tab
        click_link("user-menu-button-bookmarks")
        has_css?("#quick-access-bookmarks")
        self
      end

      def click_profile_tab
        click_link("user-menu-button-profile")
        has_css?("#quick-access-profile")
        self
      end

      def click_review_queue_tab
        click_link("user-menu-button-review-queue")
        has_css?("#quick-access-review-queue")
        self
      end

      def click_reviewable(reviewable)
        find("#quick-access-review-queue a[href$='/review/#{reviewable.id}']").click
        self
      end

      def click_summary
        find("#quick-access-profile .summary a").click
      end

      def click_logout_button
        find("#quick-access-profile .logout .btn").click
        has_css?(".d-header .login-button")
        self
      end

      def click_bookmark(bookmark)
        # Refreshing the bookmarks can replace the cached links while the menu is open.
        locator("#quick-access-bookmarks .bookmark a[href='#{bookmark.bookmarkable.url}']").click(
          timeout: Capybara.default_max_wait_time * 1000,
        )
        self
      end

      def click_topic_bookmark(topic)
        find("#quick-access-bookmarks .bookmark a", text: topic.title).click
        self
      end

      def click_notification_with_href(href_substring)
        # Refreshing the notification list can replace the link while Playwright is about to click it.
        locator(".user-menu .notification a[href*='#{href_substring}']").click(
          timeout: Capybara.default_max_wait_time * 1000,
        )
        self
      end

      def sign_out
        open
        click_profile_tab
        click_logout_button
        self
      end

      def has_group_mentioned_notification?(topic, user_that_mentioned_group, group_mentioned)
        expect(find("#quick-access-replies .group-mentioned").text).to eq(
          "#{user_that_mentioned_group.username} @#{group_mentioned.name}\n#{topic.title}",
        )
      end

      def has_user_full_name_mentioned_notification?(topic, user_that_mentioned)
        expect(find("#quick-access-replies .mentioned").text).to eq(
          "#{user_that_mentioned.name}\n#{topic.title}",
        )
      end

      def has_user_full_name_messaged_notification?(post, user)
        expect(find("#quick-access-all-notifications .private-message").text).to eq(
          "#{user.name}\n#{post.topic.title}",
        )
      end

      def has_user_full_name_bookmarked_notification?(post, user)
        expect(find("#quick-access-bookmarks .bookmark").text).to eq(
          "#{user.name}\n#{post.topic.title}",
        )
      end

      def has_user_username_mentioned_notification?(topic, user_that_mentioned)
        expect(find("#quick-access-replies .mentioned").text).to eq(
          "#{user_that_mentioned.username}\n#{topic.title}",
        )
      end

      def has_right_replies_button_count?(count)
        expect(find("#user-menu-button-replies").text).to eq(count.to_s)
      end

      def has_notification_tab?(id)
        page.has_css?("#user-menu-button-#{id}")
      end

      def has_no_notification_tab?(id)
        page.has_no_css?("#user-menu-button-#{id}")
      end

      def has_no_direct_mentions?
        page.has_no_css?(".user-menu .notification.mentioned")
      end

      def has_no_mentions_notifications_tab?
        page.has_no_css?("#user-menu-button-mentions")
      end

      def has_direct_mention_notification?(post)
        page.has_css?(
          "#quick-access-mentions .mentioned .item-description[data-topic-id='#{post.topic_id}']",
          text: post.topic.title,
        )
      end

      def has_notification_count_of?(count)
        page.has_css?(".user-menu li.notification", count: count)
      end

      def has_bookmark_count_of?(count)
        page.has_css?(".user-menu #quick-access-bookmarks li.bookmark", count: count)
      end
    end
  end
end
