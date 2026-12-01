# frozen_string_literal: true

module PageObjects
  module Components
    class DocIndexEditor < PageObjects::Components::Base
      def visit_doc_index_tab(category)
        page.visit("/c/#{category.slug}/edit/documentation")
        has_css?(".doc-category-index-tab")
        self
      end

      def switch_to_mode(mode_key)
        find(".doc-category-index-tab__mode-selector .fk-d-menu__trigger").click
        find(
          ".doc-category-index-tab__mode-option-label",
          text: I18n.t("js.doc_categories.category_settings.sidebar_structure_editor.#{mode_key}"),
        ).click
        self
      end

      def open_mode_selector
        find(".doc-category-index-tab__mode-selector .fk-d-menu__trigger").click
        self
      end

      def has_mode_option?(mode_key)
        has_css?(
          ".doc-category-index-tab__mode-option-label",
          text: I18n.t("js.doc_categories.category_settings.sidebar_structure_editor.#{mode_key}"),
        )
      end

      def has_no_mode_option?(mode_key)
        has_no_css?(
          ".doc-category-index-tab__mode-option-label",
          text: I18n.t("js.doc_categories.category_settings.sidebar_structure_editor.#{mode_key}"),
        )
      end

      def has_editor?
        has_css?(".doc-category-index-editor")
      end

      def has_no_editor?
        has_no_css?(".doc-category-index-editor")
      end

      def has_none_help?
        has_css?(".doc-category-index-tab__none-help")
      end

      def has_topic_mode?
        has_css?(".doc-category-index-tab__topic-mode")
      end

      def add_section(title:)
        find(
          "button",
          text: I18n.t("js.doc_categories.category_settings.sidebar_structure_editor.add_section"),
        ).click

        within all(".doc-category-index-editor__section").last do
          # The first section does not auto-enter edit mode and later ones do, so
          # wait for whichever of the two states arrived and then branch without
          # waiting again. Asking for the absence of one instead waits out the
          # full duration whenever it is present, which the suite treats as a
          # failure in its own right.
          has_css?(
            ".doc-category-index-editor__section-title, .doc-category-index-editor__edit-btn",
          )
          if has_css?(".doc-category-index-editor__edit-btn", wait: 0)
            find(".doc-category-index-editor__edit-btn").click
          end
          find(".doc-category-index-editor__section-title").fill_in(with: title)
          find(".doc-category-index-editor__confirm-title-btn").click
        end
        self
      end

      # Adds a section and scopes strictly to the one the click created.
      # `add_section` reaches for `.last` straight away, and `all` does not
      # retry, so it can resolve before the new section has rendered and drive
      # the previous one instead. That is tolerable where the section is built
      # before anything else exists, and not where one is added to an index
      # that already has sections.
      def add_trailing_section(title:)
        expected = section_count + 1

        find(
          "button",
          text: I18n.t("js.doc_categories.category_settings.sidebar_structure_editor.add_section"),
        ).click
        has_css?(".doc-category-index-editor__section", count: expected)

        within all(".doc-category-index-editor__section").last do
          # A section added below an existing one auto-enters title edit mode,
          # so the input is the state to wait for. The header's edit button is
          # rendered alongside it, which is why the button is not what decides.
          find("input.doc-category-index-editor__section-title").fill_in(with: title)
          find(".doc-category-index-editor__confirm-title-btn").click
        end
        self
      end

      def add_section_without_title
        find(
          "button",
          text: I18n.t("js.doc_categories.category_settings.sidebar_structure_editor.add_section"),
        ).click
        self
      end

      def has_section_title_editing?
        has_css?("input.doc-category-index-editor__section-title")
      end

      def has_no_section_title_editing?
        has_no_css?("input.doc-category-index-editor__section-title")
      end

      def has_first_section_placeholder?
        has_css?(
          ".doc-category-index-editor__section-title-label.--placeholder",
          text:
            I18n.t(
              "js.doc_categories.category_settings.sidebar_structure_editor.first_section_no_title",
            ),
        )
      end

      def click_cancel_title_edit
        find(".doc-category-index-editor__cancel-title-btn").click
        self
      end

      def add_manual_link(title:, url:)
        within all(".doc-category-index-editor__section").last do
          find(".d-combo-button-menu").click
        end
        find(
          "button",
          text: I18n.t("js.doc_categories.category_settings.sidebar_structure_editor.add_link"),
        ).click

        within all(".doc-category-index-editor__section").last do
          find(".doc-category-index-editor__link-title").fill_in(with: title)
          find(".doc-category-index-editor__link-url").fill_in(with: url)
          find(".doc-category-index-editor__confirm-edit-btn").click
        end
        self
      end

      def has_section_validation_error?
        has_css?(".doc-category-index-editor__validation-error")
      end

      def has_no_section_validation_error?
        has_no_css?(".doc-category-index-editor__validation-error")
      end

      def save_category
        changes_banner.click_save
        self
      end

      def has_pending_changes?
        changes_banner.visible?
      end

      def has_no_pending_changes?
        changes_banner.hidden?
      end

      def has_save_banner?
        changes_banner.visible? && changes_banner.element.has_css?(".btn-primary")
      end

      def select_index_topic(topic)
        find(".topic-chooser .select-kit-header").click
        has_css?(".topic-chooser .filter-input")
        find(".topic-chooser .filter-input").fill_in(with: topic.id.to_s)
        find(".topic-chooser .topic-row", text: topic.title).click
        self
      end

      def has_selected_topic?(topic)
        has_css?(".topic-chooser .select-kit-header .selected-name .name", text: topic.title)
      end

      # Batch mode replaces each row's drag handle with a checkbox, so a
      # selection is made through the row itself rather than a separate list.

      def toggle_batch_mode
        find(
          "button",
          text: I18n.t("js.doc_categories.category_settings.sidebar_structure_editor.batch_edit"),
        ).click
        self
      end

      def has_batch_bar?
        has_css?(".doc-category-index-editor__batch-bar")
      end

      def has_no_batch_bar?
        has_no_css?(".doc-category-index-editor__batch-bar")
      end

      def select_link(title)
        find("#{link_selector(title)} .doc-category-index-editor__batch-checkbox input").click
        self
      end

      def select_section(title)
        find("#{section_selector(title)} > .doc-category-index-editor__batch-checkbox input").click
        self
      end

      # The bar reports the selection in words, which is the same thing the
      # rows' checkboxes report visually. Asserting on it is what catches the
      # two disagreeing.
      def has_batch_selection_count?(count)
        has_css?(
          ".doc-category-index-editor__batch-count",
          text:
            I18n.t(
              "js.doc_categories.category_settings.sidebar_structure_editor.batch_selected_items",
              count: count,
            ),
        )
      end

      def has_no_batch_selection?
        has_css?(
          ".doc-category-index-editor__batch-count",
          text:
            I18n.t(
              "js.doc_categories.category_settings.sidebar_structure_editor.batch_select_hint",
            ),
        )
      end

      def has_checked_link?(title)
        has_css?("#{link_selector(title)} .doc-category-index-editor__batch-checkbox input:checked")
      end

      def has_unchecked_link?(title)
        has_no_css?(
          "#{link_selector(title)} .doc-category-index-editor__batch-checkbox input:checked",
        )
      end

      def batch_drag_handle
        ".doc-category-index-editor__batch-drag-handle"
      end

      # A section with no links has nothing to aim at but the section's own
      # body, which is the drop target the batch path relies on.
      def section_body_selector(title)
        "#{section_selector(title)} .doc-category-index-editor__section-body"
      end

      def has_section_title?(title)
        has_css?(".doc-category-index-editor__section-title-label", text: title)
      end

      def section_count
        all(".doc-category-index-editor__section").count
      end

      def switch_to_general_tab
        find("li.edit-category-general a").click
        self
      end

      def switch_to_doc_index_tab
        find("li.edit-category-documentation a").click
        self
      end

      # A move is the shared list's two-step interaction: open the row's handle
      # menu, then choose a destination. Rows are addressed by the accessible
      # name of their handle, which is what a screen reader user navigates by
      # and, unlike a position, is not what a reorder changes.
      def move_link(title, direction)
        link_row(title).move(direction)
        self
      end

      def move_section(title, direction)
        section_row(title).move(direction)
        self
      end

      # Sends a link to another section by name, which is the deliberate
      # cross-section move beside the step that spills into the adjacent one.
      def move_link_to_section(title, section_title)
        link_row(title).open_menu
        find(
          ".d-reorderable-list__move-item.--list",
          text: I18n.t("js.reorder.move_to_list", list: section_title),
        ).click
        self
      end

      # A destination a row cannot reach is not rendered at all, so the set the
      # menu publishes to assistive software is the set it can act on.
      def has_link_move_disabled?(title, direction)
        link_row(title).has_no_destination?(direction)
      end

      def has_link_move_available?(title, direction)
        link_row(title).has_destination?(direction)
      end

      # A move that crosses a section boundary destroys the row and builds a new
      # one under the other section, so only the destination can put focus back.
      def has_focused_move_button?(title, _direction)
        has_css?("#{link_selector(title)} .d-reorderable-list__handle:focus")
      end

      def link_row(title)
        PageObjects::Components::ReorderableList.new(link_selector(title))
      end

      # A section row contains its links' rows, and their handles carry the same
      # class, so the section's own handle has to be named as its direct child.
      def section_row(title)
        PageObjects::Components::ReorderableList.new(
          section_selector(title),
          handle: "> .d-reorderable-list__handle",
        )
      end

      def link_selector(title)
        ".doc-category-index-editor__link:has-text('#{title}')"
      end

      def section_selector(title)
        ".doc-category-index-editor__section-row:has-text('#{title}')"
      end

      # Link titles in render order, which is the only thing a reorder changes
      # and so the only thing worth measuring one against.
      def link_labels
        all(".doc-category-index-editor__link-label").map(&:text)
      end

      def section_labels
        all(".doc-category-index-editor__section-title-label").map(&:text)
      end

      def links_in_section(title)
        all(".doc-category-index-editor__section")
          .find { |section| section.text.include?(title) }
          .all(".doc-category-index-editor__link-label", minimum: 0)
          .map(&:text)
      end

      # Counted by selector rather than through `links_in_section`, whose text
      # reads cost several browser round trips per row. For a full section that
      # adds up to most of a minute on a busy runner.
      def has_links_in_section?(title, count:)
        has_css?("#{section_selector(title)} .doc-category-index-editor__link-label", count:)
      end

      def has_link_in_section?(link_title, section_title)
        has_css?("#{section_selector(section_title)} #{link_selector(link_title)}")
      end

      # Retrying matchers rather than a bare comparison against `link_labels`:
      # `drag_and_drop` drives the browser directly and so skips Capybara's
      # settle, meaning an order read straight after a drop can still be the
      # order from before it.
      def has_link_order?(titles)
        has_css?(".doc-category-index-editor__link-label", count: titles.size) &&
          link_labels == titles
      end

      def has_section_order?(titles)
        has_css?(".doc-category-index-editor__section-title-label", count: titles.size) &&
          section_labels == titles
      end

      private

      # Core's page object tracks the save bar's markup, which core is free to rename.
      def changes_banner
        PageObjects::Components::AdminChangesBanner.new
      end
    end
  end
end
