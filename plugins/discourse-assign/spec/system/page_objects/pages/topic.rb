# frozen_string_literal: true

module PageObjects
  module Pages
    class Topic < PageObjects::Pages::Base
      TOPIC_ASSIGNMENT_ROW = ".topic-assign-menu__row[data-menu-option-id^='unassign-assignment-']"

      def click_assign_topic
        find("#topic-footer-button-assign").click
      end

      def open_topic_assignment_menu
        find(".topic-assign-menu-trigger").click if has_no_css?(".topic-assign-menu", wait: 0)
        self
      end

      def click_unassign_topic
        open_topic_assignment_menu
        find("[data-menu-option-id='unassign'] .btn").click
      end

      def click_unassign_post(post)
        open_topic_assignment_menu
        find("[data-menu-option-id='unassign-from-post-#{post.id}'] .btn").click
      end

      def click_unassign_topic_assignee(user)
        find(TOPIC_ASSIGNMENT_ROW, text: user.username).find(".btn").click
      end

      def click_assign_post(post)
        within_post(post) do
          if has_css?(".post-controls .post-action-menu__show-more", wait: 0)
            find(".post-controls .post-action-menu__show-more").click
          end
          find(".post-action-menu__assign-post").click
        end
      end

      def click_edit_topic_assignment
        open_topic_assignment_menu
        find("[data-menu-option-id='reassign'] .btn").click
      end

      def has_topic_assignee?(user, note: nil)
        row = find(TOPIC_ASSIGNMENT_ROW, text: user.username)
        note.nil? || row.has_css?(".topic-assign-menu__note", text: note)
      end

      def has_no_topic_assignee?(user)
        has_no_css?(TOPIC_ASSIGNMENT_ROW, text: user.username)
      end

      def has_post_assignment?(post, assignee)
        has_css?("#post_#{post.post_number} .assigned-to", text: assignee)
      end

      def has_assigned?(args)
        has_assignment_action?(action: "assigned", **args)
      end

      def has_assigned_post?(args)
        has_assignment_action?(action: "assigned_to_post", **args)
      end

      def has_unassigned?(args)
        has_assignment_action?(action: "unassigned", **args)
      end

      def has_unassigned_from_post?(args)
        has_assignment_action?(action: "unassigned_from_post", **args)
      end

      def has_assignment_action?(args)
        assignee = args[:group]&.name || args[:user]&.username

        post_content =
          I18n.t(
            "js.action_codes.#{args[:action]}",
            path: "",
            who: "@#{assignee}",
            when: "just now",
          )

        if args[:action] == "assigned_to_post" || args[:action] == "unassigned_from_post"
          post_content.gsub!(%r{<a[^>]*>(.*?)</a>}, '\1')
        end

        if args[:at_post]
          has_css?("#post_#{args[:at_post]}#{args[:class_attribute]}", text: post_content)
        else
          has_content?(post_content)
        end
      end
    end
  end
end
