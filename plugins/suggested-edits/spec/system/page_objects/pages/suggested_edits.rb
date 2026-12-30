# frozen_string_literal: true

module PageObjects
  module Pages
    class SuggestedEdits < PageObjects::Pages::Base
      def click_suggest_edit(post)
        within_post(post) { find(".post-action-menu__suggest-edit").click }
      end

      def has_suggest_edit_button?(post)
        within_post(post) { has_css?(".post-action-menu__suggest-edit") }
      end

      def has_no_suggest_edit_button?(post)
        within_post(post) { has_no_css?(".post-action-menu__suggest-edit") }
      end

      def has_no_review_banner?
        has_no_css?(".suggested-edits-banner.--review")
      end

      def click_review
        find(".suggested-edits-banner.--review .btn-primary").click
      end

      def has_no_review_modal?
        has_no_css?(".suggested-edits-review-modal")
      end

      def apply_accepted
        find(".suggested-edits-review-footer__apply").click
      end

      def dismiss_suggestion
        find(".suggested-edits-review-footer__discard").click
      end

      def has_own_banner?
        has_css?(".suggested-edits-banner.--own")
      end

      def has_no_own_banner?
        has_no_css?(".suggested-edits-banner.--own")
      end

      def click_own_banner_edit
        find(".suggested-edits-banner.--own .btn-default").click
      end

      def click_own_banner_withdraw
        find(".suggested-edits-banner.--own .--danger").click
      end

      def select_view_mode(mode)
        find(".suggested-edits-review-modal .#{mode}-mode").click
      end

      def has_rendered_preview?(mode:, text:)
        has_css?(".suggested-edit-change-item .suggested-edit-preview__body.--#{mode}", text: text)
      end

      def has_full_post?(text:)
        has_css?(".suggested-edit-full-post__content", text:)
      end

      def has_no_full_post?(text:)
        has_no_css?(".suggested-edit-full-post__content", text:)
      end

      def has_selected_change?(label)
        has_css?(".suggested-edit-stepper__title", text: label) &&
          has_no_css?(".suggested-edit-stepper.is-away")
      end

      def has_review_complete?
        has_css?(".suggested-edit-stepper.--complete")
      end

      def accept_selected_change
        find(".suggested-edit-stepper__accept").click
      end

      def reject_selected_change
        find(".suggested-edit-stepper__reject").click
      end

      def has_source_diff?(text:)
        has_css?(".suggested-edit-change-item__diff", text: text)
      end

      def has_changed_block_markers?(count:)
        has_css?("#reply-control .ProseMirror .suggested-edit-changed-block", count:)
      end

      def has_no_changed_block_markers?
        has_no_css?("#reply-control .ProseMirror .suggested-edit-changed-block")
      end

      def has_changed_text_markers?
        has_css?("#reply-control .ProseMirror .suggested-edit-changed-text")
      end

      private

      def within_post(post)
        within(".topic-post:not(.staged) #post_#{post.post_number}") { yield }
      end
    end
  end
end
