# frozen_string_literal: true

module PageObjects
  module Components
    class DocIndexEditor < PageObjects::Components::Base
      def visit_doc_index_tab(category)
        page.visit("/c/#{category.slug}/edit/documentation")
        has_css?(".doc-category-index-tab")
        self
      end

      def within_saved_index(category)
        tab = open_new_window(:tab)
        within_window(tab) do
          visit_doc_index_tab(category)
          yield
        end
      ensure
        tab&.close
      end

      def switch_to_mode(mode_key)
        find(".doc-category-index-tab__mode-selector .fk-d-menu__trigger").click
        find(
          ".doc-category-index-tab__mode-option-label",
          text: I18n.t("js.documentation.category_settings.sidebar_structure_editor.#{mode_key}"),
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
          text: I18n.t("js.documentation.category_settings.sidebar_structure_editor.#{mode_key}"),
        )
      end

      def has_no_mode_option?(mode_key)
        has_no_css?(
          ".doc-category-index-tab__mode-option-label",
          text: I18n.t("js.documentation.category_settings.sidebar_structure_editor.#{mode_key}"),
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
        expected = section_count + 1
        add_section_without_title
        all(".doc-category-index-editor__section-title", count: expected).last.fill_in(with: title)
        self
      end

      def add_section_without_title
        find(
          "button",
          text: I18n.t("js.documentation.category_settings.sidebar_structure_editor.add_section"),
        ).click
        self
      end

      def rename_section(title, to:)
        find("#{section_selector(title)} .doc-category-index-editor__section-title").fill_in(
          with: to,
        )
      end

      def toggle_section_add_menu(title)
        find("#{section_selector(title)} .section-add-menu-trigger").click
      end

      def has_link_only_add_menu?
        menu = find(".section-add-menu-content")
        menu.has_button?(
          I18n.t("js.documentation.category_settings.sidebar_structure_editor.add_menu.topic"),
        ) &&
          menu.has_button?(
            I18n.t("js.documentation.category_settings.sidebar_structure_editor.add_menu.link"),
          ) &&
          menu.has_no_button?(
            I18n.t(
              "js.documentation.category_settings.sidebar_structure_editor.add_menu.subsection",
            ),
          )
      end

      def add_manual_link(title:, url:)
        within all(".doc-category-index-editor__section").last do
          find(".section-add-menu-trigger").click
        end
        find(
          "button",
          text: I18n.t("js.documentation.category_settings.sidebar_structure_editor.add_menu.link"),
        ).click

        within all(".doc-category-index-editor__section").last do
          find(".doc-category-index-editor__link-title").fill_in(with: title)
          find(".doc-category-index-editor__link-url").fill_in(with: url)
          find(".doc-category-index-editor__link-url").send_keys(:enter)
        end
        self
      end

      # The hidden missing-topics notice still takes up space, and its height changes when
      # the recount finishes, which moves the rows under a drag in progress.
      def has_finished_counting_unindexed_topics?
        has_no_css?(
          ".doc-category-index-editor__missing-topics-text",
          text:
            I18n.t(
              "js.documentation.category_settings.sidebar_structure_editor.unindexed_topics.checking",
            ),
          visible: :all,
        )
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

      def toggle_batch_mode
        find(
          "button",
          text: I18n.t("js.documentation.category_settings.sidebar_structure_editor.batch_edit"),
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

      def has_batch_selection_count?(count)
        has_css?(
          ".doc-category-index-editor__batch-count",
          text:
            I18n.t(
              "js.documentation.category_settings.sidebar_structure_editor.batch_selected_items",
              count: count,
            ),
        )
      end

      def has_no_batch_selection?
        has_css?(
          ".doc-category-index-editor__batch-count",
          text:
            I18n.t("js.documentation.category_settings.sidebar_structure_editor.batch_select_hint"),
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

      def section_body_selector(title)
        "#{section_selector(title)} .doc-category-index-editor__section-body"
      end

      def has_section_title?(title)
        has_css?(section_selector(title))
      end

      def has_no_section_title?(title)
        has_no_css?(section_selector(title))
      end

      def section_count
        all(".doc-category-index-editor__section", minimum: 0).count
      end

      def switch_to_general_tab
        find("li.edit-category-general a").click
        self
      end

      def switch_to_doc_index_tab
        find("li.edit-category-documentation a").click
        self
      end

      def move_link(title, direction)
        link_row(title).move(direction)
        self
      end

      def move_section(title, direction)
        section_row(title).move(direction)
        self
      end

      def hold_section_grip_with_touch(title)
        grip = find_button(I18n.t("js.reorder.handle", label: title), exact: true).native
        grip.scroll_into_view_if_needed
        box = grip.bounding_box
        x = box["x"] + box["width"] / 2
        y = box["y"] + box["height"] / 2
        dispatch_touch("touchStart", [{ x:, y: }])
        touching = true
        dispatch_touch("touchMove", [{ x: x - 30, y: }])
        yield
      ensure
        dispatch_touch("touchCancel", []) if touching
      end

      def move_link_to_section(title, section_title)
        link_row(title).open_menu
        find(".d-reorderable-list__move-item.--list", exact_text: section_title).click
        self
      end

      def has_focused_move_button?(title)
        has_css?("#{link_selector(title)} .d-reorderable-list__handle:focus")
      end

      def link_row(title)
        PageObjects::Components::ReorderableList.new(link_selector(title))
      end

      def section_row(title)
        PageObjects::Components::ReorderableList.new(
          section_selector(title),
          handle:
            "> .doc-category-index-editor__section > .doc-category-index-editor__section-header .doc-category-index-editor__move-section",
        )
      end

      def edit_link(title)
        click_button(
          I18n.t(
            "js.documentation.category_settings.sidebar_structure_editor.edit_link_title",
            title:,
          ),
          exact: true,
        )
        self
      end

      def link_selector(title)
        ".doc-category-index-editor__link:has-text('#{title}')"
      end

      def section_selector(title)
        ".doc-category-index-editor__section-row:has(> .doc-category-index-editor__section[aria-label=#{title.to_json}])"
      end

      def link_labels
        all(".doc-category-index-editor__link-label").map(&:text)
      end

      def section_labels
        all(".doc-category-index-editor__section-title").map(&:value)
      end

      def links_in_section(title)
        find(section_selector(title)).all(".doc-category-index-editor__link-label", minimum: 0).map(
          &:text
        )
      end

      # Reading every link's text incurs a browser round trip per row.
      def has_links_in_section?(title, count:)
        has_css?("#{section_selector(title)} .doc-category-index-editor__link-label", count:)
      end

      def has_link_in_section?(link_title, section_title)
        has_css?("#{section_selector(section_title)} #{link_selector(link_title)}")
      end

      def has_link_order?(titles)
        has_css?(".doc-category-index-editor__link-label", count: titles.size) &&
          link_labels == titles
      end

      def has_section_order?(titles)
        has_css?(".doc-category-index-editor__section-title", count: titles.size) &&
          section_labels == titles
      end

      private

      def dispatch_touch(type, touch_points)
        page.driver.command("Input.dispatchTouchEvent", { type:, touchPoints: touch_points })
      end

      def changes_banner
        PageObjects::Components::AdminChangesBanner.new
      end
    end
  end
end
