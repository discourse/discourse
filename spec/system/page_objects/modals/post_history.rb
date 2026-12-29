# frozen_string_literal: true

module PageObjects
  module Modals
    class PostHistory < PageObjects::Modals::Base
      MODAL_SELECTOR = ".history-modal"

      def display_raw
        body.find(".revision-display__raw").click
        self
      end

      def display_rendered
        body.find(".revision-display__rendered").click
        self
      end

      def display_unified
        find(".revision-display__unified").click
        self
      end

      def display_split
        find(".revision-display__split").click
        self
      end

      def open_layout_menu
        body.find(".revision-display__layout-trigger").click
        self
      end

      def has_unified_raw_diff?
        body.has_checked_field?("revision-content", with: "raw", visible: :all) &&
          body.has_css?(".body-diff .raw-diff")
      end

      def has_split_rendered_diff?
        body.has_css?(".body-diff .revision-content", count: 2)
      end

      def has_raw_diff?
        body.has_css?(".body-diff table.markdown")
      end

      def has_inline_diff?
        body.has_css?(".body-diff .inline-diff")
      end

      def has_content_within_viewport?
        has_css?("#{MODAL_SELECTOR} .d-modal__body") { |element| element.evaluate_script(<<~JS) }
            (() => {
              const bounds = this.getBoundingClientRect();
              return this.scrollWidth <= this.clientWidth &&
                bounds.left >= 0 && bounds.right <= window.innerWidth;
            })()
          JS
      end

      def click_previous_revision
        footer.find("button.previous-revision").click
        self
      end

      def click_next_revision
        footer.find("button.next-revision").click
        self
      end

      def previous_locale
        body.find(".revision__locale .revision-content.--previous")
      end

      def current_locale
        body.find(".revision__locale .revision-content.--current")
      end

      def current_revision
        revision_numbers.find("strong:nth-child(3)")
      end

      def has_revision_arrows_inside_controls?
        has_css?("#{footer_selector} #revision-controls button", count: 4) do |button|
          button.evaluate_script(<<~JS)
            (() => {
              const arrow = this.getBoundingClientRect();
              const controls = this.closest("#revision-controls").getBoundingClientRect();
              return arrow.left >= controls.left && arrow.right <= controls.right;
            })()
          JS
        end
      end

      def open_visibility_menu
        footer.find(".revision-visibility__trigger").click
        self
      end

      def choose_visibility(visibility)
        open_visibility_menu
        # TODO (select-kit-replacement-cleanup): Drop the old menu after rollout.
        if SiteSetting.enable_new_select_controls
          visibility_select.select(visibility)
        else
          find("#{MODAL_SELECTOR} [data-revision-visibility='#{visibility}']").click
        end
        self
      end

      def show_all_edits
        PageObjects::Components::DToggleSwitch.new(
          "#{footer_selector} .show-unlisted-revisions",
        ).toggle
        self
      end

      def has_unlisted_marker?
        body.has_css?(
          ".revision-details__unlisted",
          text: I18n.t("js.post.revisions.unlisted.label"),
        )
      end

      def has_no_unlisted_marker?
        body.has_no_css?(".revision-details__unlisted")
      end

      def destroy_revisions
        # TODO (select-kit-replacement-cleanup): Drop the old menu after rollout.
        return visibility_select.select("delete") if SiteSetting.enable_new_select_controls
        find("#{MODAL_SELECTOR} .destroy-revision").click
      end

      def has_destroy_revisions_button?
        return visibility_select.has_option?("delete") if SiteSetting.enable_new_select_controls
        has_css?("#{MODAL_SELECTOR} .destroy-revision")
      end

      def has_tag_changes?
        body.has_css?(".-tag-revisions")
      end

      def has_hidden_diff_notice?
        body.has_css?(".revision__hidden-notice", text: I18n.t("js.post.revisions.diff_hidden"))
      end

      def has_no_hidden_diff_notice?
        body.has_no_css?(".revision__hidden-notice")
      end

      def has_body_diff?(text)
        body.has_css?(".body-diff", text: text)
      end

      def has_no_body_diff?(text)
        body.has_no_css?(".body-diff", text: text)
      end

      def previous_tags
        body.find(".-tag-revisions .tag-revision__wrapper:first-child")
      end

      def current_tags
        body.find(".-tag-revisions .tag-revision__wrapper:last-child")
      end

      def deleted_tags
        body.all(".-tag-revisions .discourse-tag.diff-del").map(&:text)
      end

      def has_deleted_tag?(name)
        body.has_css?(".-tag-revisions .discourse-tag.diff-del", exact_text: name)
      end

      def inserted_tags
        body.all(".-tag-revisions .discourse-tag.diff-ins").map(&:text)
      end

      private

      def visibility_select
        PageObjects::Components::UiKit::DSelect.by_identifier("revision-visibility")
      end

      def revision_numbers
        footer.find("#revision-numbers")
      end
    end
  end
end
