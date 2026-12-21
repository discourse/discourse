# frozen_string_literal: true

module PageObjects
  module Pages
    class BoardsBoardViewer < PageObjects::Pages::Base
      def visit_board(board)
        page.visit "/boards/#{board.slug}/#{board.id}"
        self
      end

      def visit_board_with_slug(slug, board)
        page.visit "/boards/#{slug}/#{board.id}"
        self
      end

      def has_column?(title)
        has_css?(".discourse-boards-column__title", text: /#{Regexp.escape(title)}/i)
      end

      def has_no_column?(title)
        has_no_css?(".discourse-boards-column__title", text: /#{Regexp.escape(title)}/i)
      end

      def has_card_in_column?(column_title, card_title)
        within(find(".discourse-boards-column", text: /#{Regexp.escape(column_title)}/i)) do
          has_css?(".discourse-boards-card__title", text: card_title)
        end
      end

      def has_no_card_in_column?(column_title, card_title)
        within(find(".discourse-boards-column", text: /#{Regexp.escape(column_title)}/i)) do
          has_no_css?(".discourse-boards-card__title", text: card_title)
        end
      end

      def card_count_in_column(column_title)
        within(find(".discourse-boards-column", text: /#{Regexp.escape(column_title)}/i)) do
          all(".discourse-boards-card").count
        end
      end

      def drag_card_to_column(card_title, target_column_title)
        card = find(".discourse-boards-card[data-drag-source]", text: card_title)
        column =
          find(
            ".discourse-boards-column[data-drop-target]",
            text: /#{Regexp.escape(target_column_title)}/i,
          )
        drag_and_drop(
          source: ".discourse-boards-card[data-card-id='#{card["data-card-id"]}']",
          target: ".discourse-boards-column[data-column-id='#{column["data-column-id"]}']",
        )
        self
      end

      def has_board_title?(title)
        has_css?(".discourse-boards-board-viewer__title", text: title)
      end

      def has_draggable_card?(card_title)
        has_css?(".discourse-boards-card[data-drag-source]", text: card_title)
      end

      def has_no_draggable_card?(card_title)
        has_css?(".discourse-boards-card:not([data-drag-source])", text: card_title)
      end

      def has_tag_on_card?(card_title, tag_name)
        within(find(".discourse-boards-card", text: card_title)) do
          has_css?(".discourse-tag", text: tag_name)
        end
      end

      def has_no_tag_on_card?(card_title, tag_name)
        within(find(".discourse-boards-card", text: card_title)) do
          has_no_css?(".discourse-tag", text: tag_name)
        end
      end

      def has_category_on_card?(card_title)
        within(find(".discourse-boards-card", text: card_title)) do
          has_css?(".discourse-boards-card__category")
        end
      end

      def has_activity_indicator?(card_title, type)
        has_css?(".discourse-boards-card.#{type}", text: card_title)
      end

      def has_add_card_button_in_column?(column_title)
        within(find(".discourse-boards-column", text: /#{Regexp.escape(column_title)}/i)) do
          has_css?(".discourse-boards-column__add-btn")
        end
      end

      def has_no_add_card_button_in_column?(column_title)
        within(find(".discourse-boards-column", text: /#{Regexp.escape(column_title)}/i)) do
          has_no_css?(".discourse-boards-column__add-btn")
        end
      end

      def click_add_card(column_title)
        within(find(".discourse-boards-column", text: /#{Regexp.escape(column_title)}/i)) do
          find(".discourse-boards-column__add-btn").click
        end
        find(
          "[data-content][data-identifier='boards-column-add'] .btn-transparent",
          text: I18n.t("js.boards.board.add_card"),
        ).click
        has_css?(".discourse-boards-card-detail-modal")
        self
      end

      def click_add_topic_as_card(column_title)
        within(find(".discourse-boards-column", text: /#{Regexp.escape(column_title)}/i)) do
          find(".discourse-boards-column__add-btn").click
        end
        find(
          "[data-content][data-identifier='boards-column-add'] .btn-transparent",
          text: I18n.t("js.boards.board.add_topic_as_card"),
        ).click
        has_css?(".discourse-boards-add-topic-as-card-modal")
        self
      end

      def fill_topic_search(value)
        within(".discourse-boards-add-topic-as-card-modal") do
          find("input.topic-search-input").fill_in(with: value)
        end
        self
      end

      def select_topic_search_result(topic_id)
        locator(".internal-link-results a[data-topic-id='#{topic_id}']").click(
          timeout: page.config.default_max_wait_time * 1000,
        )
        self
      end

      def submit_topic_search
        within(".discourse-boards-add-topic-as-card-modal") do
          find(".d-modal__footer .btn-primary").click
        end
        self
      end

      def submit_topic_search_with_enter
        within(".discourse-boards-add-topic-as-card-modal") do
          find("input.topic-search-input").send_keys(:enter)
        end
        self
      end

      def has_no_add_topic_as_card_modal?
        has_no_css?(".discourse-boards-add-topic-as-card-modal")
      end

      def fill_card_title(title)
        fill_card_detail_title(title)
      end

      def submit_card
        save_card_detail
      end

      def has_floater_card_in_column?(column_title, card_title)
        within(find(".discourse-boards-column", text: /#{Regexp.escape(column_title)}/i)) do
          has_css?(".discourse-boards-card--floater", text: card_title)
        end
      end

      def open_card_actions(card_title)
        find(".discourse-boards-card", text: card_title).right_click
        self
      end

      def has_edit_card_action?
        has_css?(
          "[data-content][data-identifier='boards-card-actions'] .btn-transparent .d-button-label",
          text: I18n.t("js.edit"),
        )
      end

      def click_edit_card
        find(
          "[data-content][data-identifier='boards-card-actions'] .btn-transparent",
          text: I18n.t("js.edit"),
        ).click
        self
      end

      def has_card_detail_modal?
        has_css?(".discourse-boards-card-detail-modal")
      end

      def has_read_only_card_title?(title)
        has_css?(
          ".discourse-boards-card-detail-modal .discourse-boards-editable-title__text",
          exact_text: title,
        )
      end

      def has_card_detail_header_title?(title)
        has_css?(".discourse-boards-card-detail-modal .d-modal__title-text", exact_text: title)
      end

      def has_card_detail_notes?(html_selector, text:)
        has_css?(
          ".discourse-boards-card-detail-modal .discourse-boards-card-detail__notes #{html_selector}",
          text:,
        )
      end

      def has_card_detail_assignee?(name)
        has_css?(
          ".discourse-boards-card-detail-modal .discourse-boards-card-detail__tags .assigned-to",
          text: name,
        )
      end

      def has_no_card_detail_form?
        has_no_css?(".discourse-boards-card-detail-modal .form-kit")
      end

      def has_no_image_with_error_handler_in_card_detail?
        has_no_css?(".discourse-boards-card-detail-modal img[onerror]", visible: :all)
      end

      def fill_card_detail_title(new_title)
        within(".discourse-boards-card-detail-modal") do
          if has_css?(".discourse-boards-editable-title__input", wait: 0)
            find(".discourse-boards-editable-title__input").set(new_title)
          else
            find(".discourse-boards-editable-title__text").click
            find(".discourse-boards-editable-title__input").set(new_title)
          end
        end
        self
      end

      def select_card_detail_tag(tag_name)
        tag_chooser =
          PageObjects::Components::SelectKit.new(".discourse-boards-card-detail-modal .tag-chooser")
        tag_chooser.expand
        tag_chooser.search(tag_name)
        tag_chooser.select_row_by_name(tag_name)
        tag_chooser.collapse
        self
      end

      def create_card_detail_tag(tag_name)
        tag_chooser =
          PageObjects::Components::SelectKit.new(".discourse-boards-card-detail-modal .tag-chooser")
        tag_chooser.expand
        tag_chooser.search(tag_name)
        tag_chooser.select_row_by_value(tag_name)
        tag_chooser.collapse
        self
      end

      def has_card_detail_tag?(tag_name)
        tag_chooser =
          PageObjects::Components::SelectKit.new(".discourse-boards-card-detail-modal .tag-chooser")
        tag_chooser.has_selected_name?(tag_name)
      end

      def save_card_detail
        within(".discourse-boards-card-detail-modal") do
          find(".form-kit__actions button[type='submit']").click
        end
        self
      end

      def cancel_card_detail
        within(".discourse-boards-card-detail-modal") do
          find(".d-modal-cancel", text: I18n.t("js.cancel")).click
        end
        self
      end

      def has_fullscreen?
        has_css?(".discourse-boards-board-viewer.discourse-boards-board-viewer--fullscreen")
      end

      def has_no_fullscreen?
        has_no_css?(".discourse-boards-board-viewer.discourse-boards-board-viewer--fullscreen")
      end

      def open_controls_menu
        find(
          ".discourse-boards-board-viewer__controls [data-identifier='boards-board-controls']",
        ).click
        self
      end

      def has_no_controls_menu?
        has_no_css?(
          ".discourse-boards-board-viewer__controls [data-identifier='boards-board-controls']",
        )
      end

      def click_fullscreen
        find(
          ".discourse-boards-board-viewer__controls .btn-flat[title='#{I18n.t("js.boards.board.fullscreen")}']",
        ).click
        self
      end

      def click_exit_fullscreen
        find(".discourse-boards-board-viewer__exit-fullscreen").click
        self
      end

      def has_board_settings_option?
        has_css?(
          "[data-content][data-identifier='boards-board-controls'] .btn-transparent .d-button-label",
          text: I18n.t("js.boards.board.board_settings"),
        )
      end

      def has_no_board_settings_option?
        has_no_css?(
          "[data-content][data-identifier='boards-board-controls'] .btn-transparent .d-button-label",
          text: I18n.t("js.boards.board.board_settings"),
        )
      end

      def open_board_settings
        open_controls_menu
        find(
          "[data-content][data-identifier='boards-board-controls'] .btn-transparent",
          text: I18n.t("js.boards.board.board_settings"),
        ).click
        has_css?(".discourse-boards-board-settings-modal")
        self
      end

      def add_label(tag_name)
        within(".discourse-boards-board-settings-modal") do
          find(".discourse-boards-label-settings__add").click
        end
        tag_chooser =
          PageObjects::Components::SelectKit.new(
            ".discourse-boards-label-settings__row:last-child .mini-tag-chooser",
          )
        tag_chooser.expand
        tag_chooser.search(tag_name)
        tag_chooser.select_row_by_name(tag_name)
        self
      end

      def label_row_selector(position)
        ".discourse-boards-label-settings__row:nth-child(#{position})"
      end

      def move_label_up(position)
        PageObjects::Components::ReorderableList.new(label_row_selector(position)).move(:up)
        self
      end

      def drag_label_above(source_position, target_position)
        drag_and_drop(
          source: "#{label_row_selector(source_position)} .d-reorderable-list__handle",
          target: label_row_selector(target_position),
          target_position: {
            x: 100,
            y: 1,
          },
        )
        self
      end

      def toggle_label_color_menu(position)
        find("#{label_row_selector(position)} .discourse-boards-label-settings__color-button").click
        self
      end

      def pick_label_color(color)
        find("[data-content][data-identifier='boards-label-color'] [data-color='#{color}']").click
        self
      end

      def has_label_color_sheet?
        has_css?(".fk-d-menu-modal[data-identifier='boards-label-color']")
      end

      def has_no_label_color_menu?
        has_no_css?("[data-content][data-identifier='boards-label-color']")
      end

      def has_label_setting?(position, tag_name)
        has_css?("#{label_row_selector(position)} .select-kit-header[data-name='#{tag_name}']")
      end

      def has_label_setting_color?(position, color)
        has_css?(
          "#{label_row_selector(position)} .discourse-boards-label-settings__color-button[style*='#{color}']",
        )
      end

      def save_board_settings
        find(".discourse-boards-board-settings-modal__save-board").click
        has_no_css?(".discourse-boards-board-settings-modal")
        self
      end

      def has_label_on_card?(card_title, label_text)
        within(find(".discourse-boards-card", text: card_title)) do
          has_css?(".discourse-boards-card__labels .discourse-boards-label[title='#{label_text}']")
        end
      end

      def has_labels_on_card_in_order?(card_title, label_texts)
        adjacent_labels =
          label_texts.map { |text| ".discourse-boards-label[title='#{text}']" }.join(" + ")
        within(find(".discourse-boards-card", text: card_title)) do
          has_css?(".discourse-boards-card__labels #{adjacent_labels}")
        end
      end

      def has_label_color_on_card?(card_title, label_text, color)
        within(find(".discourse-boards-card", text: card_title)) do
          has_css?(".discourse-boards-label[title='#{label_text}'][style*='#{color}']")
        end
      end

      def visit_card(board, card)
        page.visit "/boards/#{board.slug}/#{board.id}/cards/#{card.id}"
        self
      end

      def has_no_card_detail_modal?
        has_no_css?(".discourse-boards-card-detail-modal")
      end

      def click_floater_card(card_title)
        find(".discourse-boards-card--floater", text: card_title).click
        self
      end

      def has_card_tag?(card_title, tag_name)
        within(find(".discourse-boards-card--floater", text: card_title)) do
          has_css?(".discourse-tag", text: tag_name)
        end
      end

      def has_card_notes_indicator?(card_title)
        within(find(".discourse-boards-card--floater", text: card_title)) do
          has_css?(".discourse-boards-card__notes-indicator")
        end
      end

      def click_topic_card(card_title)
        find(".discourse-boards-card:not(.discourse-boards-card--floater)", text: card_title).click
        self
      end

      def has_topic_card_detail_modal?
        has_css?(".discourse-boards-topic-card-detail-modal")
      end

      def has_no_topic_card_detail_modal?
        has_no_css?(".discourse-boards-topic-card-detail-modal")
      end

      def has_topic_card_detail_cooked?
        within(".discourse-boards-topic-card-detail-modal") do
          has_css?(".discourse-boards-topic-card-detail__cooked")
        end
      end

      def has_topic_card_detail_category?
        within(".discourse-boards-topic-card-detail-modal") { has_css?(".badge-category__wrapper") }
      end

      def has_topic_card_detail_tags?
        within(".discourse-boards-topic-card-detail-modal") do
          has_css?(".discourse-boards-topic-card-detail__tags")
        end
      end

      def has_topic_card_detail_reply_count?
        within(".discourse-boards-topic-card-detail-modal") do
          has_css?(".discourse-boards-topic-card-detail__stats")
        end
      end

      def click_topic_card_view_topic
        within(".discourse-boards-topic-card-detail-modal") { find(".btn-primary").click }
        self
      end

      def has_constraint_fix_modal?
        has_css?(".discourse-boards-constraint-fix-modal")
      end

      def click_constraint_fix_category(category_id)
        find(".discourse-boards-constraint-fix-modal [data-category-id='#{category_id}']").click
        self
      end

      def click_constraint_fix_tag(tag_name)
        find(".discourse-boards-constraint-fix-modal [data-tag-name='#{tag_name}']").click
        self
      end

      def click_constraint_fix_confirm
        PageObjects::Modals::Base.new(
          body_selector: ".discourse-boards-constraint-fix-modal",
        ).click_primary_button
        self
      end
    end
  end
end
