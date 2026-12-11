# frozen_string_literal: true

module PageObjects
  module Pages
    class Review < PageObjects::Pages::Base
      REVIEWABLE_ACTION_DROPDOWN = ".reviewable-action-dropdown"
      ANSWERS =
        ".review-item__moderator-actions > .reviewable-action, " \
          ".review-item__moderator-actions > #{REVIEWABLE_ACTION_DROPDOWN}"

      def has_no_standalone_classification?
        has_no_css?(".review-item__classify, .dsa-classification")
      end

      def visit_reviewable(reviewable)
        page.visit("/review/#{reviewable.id}")
        self
      end

      # Reaching a reviewable through the user menu keeps the app running, which
      # is the only way to exercise the state a reviewable item carries over from
      # the previously displayed one. `visit_reviewable` always starts afresh.
      def visit_reviewable_from_user_menu(reviewable)
        PageObjects::Components::UserMenu.new.open.click_review_queue_tab.click_reviewable(
          reviewable,
        )
        reviewable_by_id(reviewable.id)
        self
      end

      def select_bundled_action(reviewable, value, bundle_index: nil)
        within(reviewable_by_id(reviewable.id)) do
          dropdown =
            if bundle_index
              PageObjects::Components::SelectKit.new(
                "#{REVIEWABLE_ACTION_DROPDOWN}:nth-of-type(#{bundle_index})",
              )
            else
              reviewable_action_dropdown
            end
          dropdown.select_row_by_value(value)
        end
      end

      def select_action(reviewable, value)
        within(reviewable_by_id(reviewable.id)) do
          find(".reviewable-action.#{value.dasherize}").click
        end
      end

      # Pass confirm: false for reviewables that require a rejection reason, as
      # those open a modal instead of the confirmation dialog.
      def delete_user_from_reviewable(reviewable, action, confirm: true)
        select_bundled_action(reviewable, action, bundle_index: 1)
        PageObjects::Components::Dialog.new.click_danger if confirm
      end

      def has_reviewable_action_dropdown?
        page.has_css?(REVIEWABLE_ACTION_DROPDOWN)
      end

      def has_no_reviewable_action_dropdown?
        page.has_no_css?(REVIEWABLE_ACTION_DROPDOWN)
      end

      def has_no_reviewable_actions?(reviewable)
        within(reviewable_by_id(reviewable.id)) do
          page.has_no_css?(".reviewable-action, #{REVIEWABLE_ACTION_DROPDOWN}")
        end
      end

      def has_help_resources?
        has_css?(".review-item__resources", text: I18n.t("js.review.need_help"))
      end

      def has_reviewable_items?(count:)
        page.has_css?(".review-item", count: count)
      end

      def has_reviewable_with_rejection_reason?(reviewable, rejection_reason)
        reviewable_by_id(reviewable.id).has_css?(
          ".reviewable-user-details.reject-reason .value",
          text: rejection_reason,
        )
      end

      def has_scrub_button?(reviewable)
        within(reviewable_by_id(reviewable.id)) { page.has_css?(".user-scrub") }
      end

      def click_scrub_user_button
        find(".user-scrub").click
      end

      def has_reviewable_with_scrubbed_by?(reviewable, scrubbed_by)
        within(reviewable_by_id(reviewable.id)) do
          page.has_css?(".reviewable-user-details.scrubbed-by .value", text: scrubbed_by)
        end
      end

      def has_reviewable_with_scrubbed_reason?(reviewable, scrubbed_reason)
        within(reviewable_by_id(reviewable.id)) do
          page.has_css?(".reviewable-user-details.scrubbed-reason .value", text: scrubbed_reason)
        end
      end

      def has_reviewable_with_scrubbed_at?(reviewable, scrubbed_at)
        within(reviewable_by_id(reviewable.id)) do
          page.has_css?(".reviewable-user-details.scrubbed-at .value", text: scrubbed_at)
        end
      end

      def has_no_error_dialog_visible?
        page.has_no_css?("dialog-container .dialog-content")
      end

      def click_ignore_all_unknown_reviewables
        find(".unknown-reviewables__options button").click
        find(".dialog-footer .btn-danger").click
      end

      def has_information_about_unknown_reviewables_visible?
        page.has_css?(".unknown-reviewables")
      end

      def has_no_information_about_unknown_reviewables_visible?
        page.has_no_css?(".unknown-reviewables")
      end

      def has_listing_for_unknown_reviewables_plugin?(reviewable_type, plugin_name)
        page.has_css?(
          ".unknown-reviewables ul li",
          text:
            I18n.t(
              "js.review.unknown.reviewable_known_source",
              reviewableType: reviewable_type,
              pluginName: plugin_name,
            ),
        )
      end

      def has_listing_for_unknown_reviewables_unknown_source?(reviewable_type)
        page.has_css?(
          ".unknown-reviewables ul li",
          text:
            I18n.t("js.review.unknown.reviewable_unknown_source", reviewableType: reviewable_type),
        )
      end

      def click_claim_reviewable
        find(".reviewable-claimed-topic .claim").click
      end

      def click_unclaim_reviewable
        find(".reviewable-claimed-topic .unclaim").click
      end

      def has_context_question?(reviewable, text)
        within(reviewable_by_id(reviewable.id)) do
          page.has_css?(".review-item__aside-title", text: text)
        end
      end

      def flagged_context_question(reviewable_type, flag_type)
        I18n.t(
          "js.review.context_question.is_this_post",
          reviewable_type: I18n.t("js.review.types.#{reviewable_type}.noun"),
          reviewable_human_score_types: I18n.t("post_action_types.#{flag_type}.title").downcase,
        )
      end

      def has_no_context_question?(reviewable, text)
        within(reviewable_by_id(reviewable.id)) do
          page.has_no_css?(".review-item__aside-title", text: text)
        end
      end

      def flag_reason_component
        PageObjects::Components::Review::FlagReason.new
      end

      def topic_link_component
        PageObjects::Components::Review::TopicLink.new
      end

      def has_history_items?(count:)
        page.has_css?(".timeline-event", count: count)
      end

      def has_note?(content)
        page.has_css?(".timeline-event__description", text: content, normalize_ws: true)
      end

      def has_no_note?(content)
        page.has_no_css?(".timeline-event__description", text: content, normalize_ws: true)
      end

      def has_claimed_history_item?(user)
        page.has_css?(".timeline-event__icon .d-icon-user-plus") &&
          has_timeline_event_title?("claimed_by", username: user.username)
      end

      def has_unclaimed_history_item?(user)
        page.has_css?(".timeline-event__icon .d-icon-user-xmark") &&
          has_timeline_event_title?("unclaimed_by", username: user.username)
      end

      def has_created_at_history_item?
        page.has_css?(".timeline-event__icon .d-icon-pen-to-square") &&
          has_timeline_event_title?("target_created_by")
      end

      # The title ends in a relative date and its parts are separate elements, so match it with a
      # pattern built from the translation.
      def has_timeline_event_title?(key, username: nil)
        title =
          Regexp
            .escape(I18n.t("js.review.timeline.#{key}"))
            .sub("%\\{username\\}", username ? Regexp.escape(username) : ".*")
            .sub("%\\{relativeDate\\}", ".+")
            .gsub("\\ ", "\\s*")
        page.has_css?(".timeline-event__title", text: Regexp.new(title))
      end

      def click_timeline_tab
        find(".action-list li.timeline").click
      end

      def click_insights_tab
        find(".action-list li.insights").click
      end

      def has_reviewable_with_no_problem_found_status?(reviewable)
        within(reviewable_by_id(reviewable.id)) do
          page.has_css?(".review-item__status.--no-problem-found")
        end
      end

      def has_reviewable_with_problem_confirmed_status?(reviewable)
        within(reviewable_by_id(reviewable.id)) do
          page.has_css?(".review-item__status.--problem-confirmed")
        end
      end

      def has_problem_confirmed_item_in_timeline?(reviewable)
        within(reviewable_by_id(reviewable.id)) do
          has_timeline_event_title?("problem_confirmed_by")
        end
      end

      def has_reviewable_with_pending_status?(reviewable)
        within(reviewable_by_id(reviewable.id)) { page.has_css?(".review-item__status.--pending") }
      end

      def has_reviewable_with_ignored_status?(reviewable)
        within(reviewable_by_id(reviewable.id)) { page.has_css?(".review-item__status.--ignored") }
      end

      def has_no_problem_found_item_in_timeline?(reviewable)
        within(reviewable_by_id(reviewable.id)) { has_timeline_event_title?("no_problem_found_by") }
      end

      def has_reviewable_with_status?(reviewable, status)
        within(reviewable_by_id(reviewable.id)) do
          page.has_css?(".review-item__status.--#{status}")
        end
      end

      def has_reviewable_with_approved_status?(reviewable)
        within(reviewable_by_id(reviewable.id)) { page.has_css?(".review-item__status.--approved") }
      end

      def has_reviewable_with_rejected_status?(reviewable)
        within(reviewable_by_id(reviewable.id)) { page.has_css?(".review-item__status.--rejected") }
      end

      def has_rejected_item_in_timeline?(reviewable)
        within(reviewable_by_id(reviewable.id)) { has_timeline_event_title?("rejected_by") }
      end

      def has_approved_item_in_timeline?(reviewable)
        within(reviewable_by_id(reviewable.id)) { has_timeline_event_title?("approved_by") }
      end

      def has_answers_starting_with?(reviewable, labels)
        within(reviewable_by_id(reviewable.id)) do
          page.has_css?(ANSWERS, minimum: labels.size) &&
            all(ANSWERS).first(labels.size).map { |answer| answer.text.delete("\u200B").strip } ==
              labels
        end
      end

      def has_first_answer?(reviewable, css_class)
        within(reviewable_by_id(reviewable.id)) do
          page.has_css?(ANSWERS) && all(ANSWERS).first[:class].split.include?(css_class)
        end
      end

      def has_reviewables?(reviewables)
        reviewable_ids = reviewables.map(&:id)
        page.has_css?(".review-item", count: reviewables.size) &&
          reviewable_ids.all? { |id| page.has_css?(".review-item[data-reviewable-id='#{id}']") }
      end

      def click_approve_user_button
        find(".user-approve-user").click
      end

      def fill_post_content(content)
        find(".d-editor-input").fill_in(with: content)
      end

      def save_post_edit
        find(".reviewable-action.save-edit").click
      end

      def has_ip_lookup_info?
        page.has_css?(".reviewable-ip-lookup")
      end

      def has_no_ip_lookup_info?
        page.has_no_css?(".reviewable-ip-lookup")
      end

      def has_ip_location?(location)
        page.has_text?(location)
      end

      def has_ip_hostname?(hostname)
        page.has_text?(hostname)
      end

      def has_ip_lookup_modal?
        page.has_css?(".ip-lookup-other-accounts-modal")
      end

      def has_account_in_modal?(username)
        within(".ip-lookup-other-accounts-modal") { page.has_text?(username) }
      end

      def has_other_accounts_link?(count:)
        page.has_button?(I18n.t("js.ip_lookup.other_accounts_with_ip", count: count))
      end

      def click_other_accounts_link
        find(".ip-lookup-other-accounts-link").click
      end

      def click_edit_post_button
        find(".reviewable-action.edit").click
      end

      private

      def reviewable_by_id(id)
        find(".review-item[data-reviewable-id=\"#{id}\"]")
      end

      def reviewable_action_dropdown
        @reviewable_action_dropdown ||=
          PageObjects::Components::SelectKit.new(REVIEWABLE_ACTION_DROPDOWN)
      end
    end
  end
end
