# frozen_string_literal: true

module PageObjects
  module Pages
    class Topic < PageObjects::Pages::Base
      def click_assign_topic
        find("#topic-footer-button-assign").click
      end

      def click_unassign_topic
        find("#topic-footer-dropdown-reassign").click
        find("[data-value='unassign']").click
      end

      def click_unassign_post(post)
        find("#topic-footer-dropdown-reassign").click
        data_value = "unassign-from-post-#{post.id}"
        find("[data-value=\"#{data_value}\"]").click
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
        find("#topic-footer-dropdown-reassign").click
        find("[data-value='reassign']").click
      end

      def has_topic_assignee?(user, note: nil)
        within("#post_1 .assigned-to") do
          row = find(".assigned-to__assignment", text: "@#{user.username}")
          note ? row.has_css?(".assigned-to__note", text: note) : row.has_content?(user.username)
        end
      end

      def has_no_topic_assignee?(user)
        has_no_css?("#post_1 .assigned-to__assignee", text: "@#{user.username}")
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
