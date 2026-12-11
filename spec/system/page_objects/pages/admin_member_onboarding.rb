# frozen_string_literal: true

module PageObjects
  module Pages
    class AdminMemberOnboarding < Base
      def open
        visit("/admin/config/member-onboarding")
        self
      end

      def add_suggestion(title)
        within(".admin-member-onboarding__suggestion", text: title) do
          click_button("Add to checklist", exact: true)
        end
      end

      def has_suggestion?(title)
        has_css?(".admin-member-onboarding__suggestion", text: title)
      end

      def has_no_suggestion?(title)
        has_no_css?(".admin-member-onboarding__suggestion", text: title)
      end

      def has_no_more_suggestions?
        has_css?(
          ".admin-member-onboarding__suggestions",
          text: I18n.t("admin_js.admin.config.member_onboarding.suggestions_empty"),
        )
      end

      def editor
        PageObjects::Components::FormKit.new(".admin-member-onboarding-item-form .form-kit")
      end

      def start_item
        find(".admin-member-onboarding__header-add-item").click
      end

      def add_item(title, destination: :profile)
        start_item
        editor.field("title").fill_in(title)
        editor.field("description").fill_in("Welcome to the community.")
        editor.field("link_type").select(destination.to_s)
        editor.field("button_text").fill_in("Get started")
        editor.submit
      end

      def edit_item(title)
        within(".d-reorderable-list__row", text: title) { click_button("Edit") }
      end

      def has_saved_item?(title)
        has_css?(".admin-member-onboarding__items .admin-member-onboarding__item", text: title) &&
          has_no_css?(".admin-member-onboarding-item-form")
      end

      def has_checklist_row?(title, description)
        has_css?(
          ".admin-member-onboarding__items .admin-member-onboarding__row",
          text: title,
        ) do |row|
          row.has_css?(".admin-member-onboarding__item-title", text: title) &&
            row.has_css?(".admin-member-onboarding__item-description", text: description) &&
            row.has_button?("Edit") && row.has_css?(".d-reorderable-list__handle") &&
            row.has_css?(".d-reorderable-list__remove")
        end
      end

      def has_preview_row?(title, description, button, path)
        has_css?(".admin-member-onboarding__preview .onboarding-step", text: title) do |row|
          row.has_css?(".onboarding-step__title", text: title) &&
            row.has_css?(".onboarding-step__description", text: description) &&
            row.has_button?(title, exact: true) && row.has_link?(button, href: path) &&
            row.has_no_button?("Edit") &&
            row.has_no_css?(".d-reorderable-list__handle, .d-reorderable-list__remove")
        end
      end

      def has_suggestion_row?(title, description)
        has_css?(".admin-member-onboarding__suggestion", text: title) do |row|
          row.has_css?(".admin-member-onboarding__item-title", text: title) &&
            row.has_css?(".admin-member-onboarding__item-description", text: description) &&
            row.has_button?("Add to checklist", exact: true) && row.has_no_button?("Edit") &&
            row.has_no_css?(".d-reorderable-list__handle, .d-reorderable-list__remove")
        end
      end

      def toggle_preview(title)
        within(".admin-member-onboarding__preview") { click_button(title, exact: true) }
      end

      def has_progress?(text)
        has_css?(
          ".admin-member-onboarding__preview .member-onboarding-checklist__progress",
          text: text,
        )
      end

      def has_preview_link?(path)
        has_css?(
          ".admin-member-onboarding__preview a[href='#{path}'][target='_blank'][rel='noopener noreferrer']",
        )
      end

      def leave_item_form
        find(".back-button").click
      end

      def has_item_form?(title)
        has_css?(
          ".admin-member-onboarding-item-form .admin-config-area-card__title",
          text: title,
        ) && has_button?("Save item", exact: true)
      end

      def has_destination_field?(label)
        has_css?(
          ".admin-member-onboarding-item-form .form-kit__field label",
          text: label,
          exact_text: true,
        )
      end

      def destination_chooser
        PageObjects::Components::SelectKit.new(".admin-member-onboarding-item-form .select-kit")
      end

      def choose_destination(name)
        search_destination(name)
        select_destination(name)
      end

      def search_destination(name)
        destination_chooser.expand
        destination_chooser.search(name)
      end

      def select_destination(name)
        destination_chooser.select_row_by_name(name)
      end

      def has_channel_option?(channel)
        has_css?(".member-onboarding-channel-chooser .select-kit-row", text: channel.name) do |row|
          row.has_css?(".d-icon-d-chat")
        end
      end

      def has_selected_channel?(channel)
        has_css?(
          ".member-onboarding-channel-chooser .select-kit-header",
          text: channel.name,
        ) { |header| header.has_css?(".d-icon-d-chat") }
      end

      def has_selected_destination?(name)
        has_css?(".admin-member-onboarding-item-form .select-kit-header", text: name)
      end

      def has_destination_error?
        has_css?(".admin-member-onboarding-item-form .form-kit__errors")
      end

      def reset_preview
        click_button("Reset preview")
      end

      def minimize_preview
        within(".admin-member-onboarding__preview") { click_button("Minimize", exact: true) }
      end

      def expand_preview
        within(".admin-member-onboarding__preview") { click_button("Expand", exact: true) }
      end

      def dismiss_preview
        within(".admin-member-onboarding__preview") do
          click_button("Dismiss checklist", exact: true)
        end
      end

      def has_no_preview?
        has_no_css?(".admin-member-onboarding__preview .member-onboarding-checklist")
      end

      def leave_page
        find(".d-breadcrumbs a", text: I18n.t("js.admin_title"), exact_text: true).click
      end

      def has_order?(titles)
        titles.each_with_index.all? do |title, index|
          has_css?(".d-reorderable-list__row:nth-child(#{index + 1})", text: title)
        end
      end

      def move_first_down
        find(".d-reorderable-list__row:first-child .d-reorderable-list__handle").send_keys(
          %i[alt down],
        )
      end

      def drag_last_to_top
        drag_and_drop(
          source: ".d-reorderable-list__row:last-child .d-reorderable-list__handle",
          target: ".d-reorderable-list__row:first-child",
          target_position: {
            x: 100,
            y: 1,
          },
        )
      end

      def remove_item(title)
        within(".d-reorderable-list__row", text: title) do
          find(".d-reorderable-list__remove").click
        end
      end

      def has_no_item?(title)
        has_no_css?(".admin-member-onboarding__items .admin-member-onboarding__item", text: title)
      end
    end
  end
end
