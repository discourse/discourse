# frozen_string_literal: true
module PageObjects
  module Modals
    class TopicBulkActions < PageObjects::Modals::Base
      MODAL_SELECTOR = ".topic-bulk-actions-modal"

      def category_selector
        if find(".category-chooser, .d-select-category").matches_css?(".d-select", wait: 0)
          PageObjects::Components::UiKit::DSelect.at(".d-select-category")
        else
          PageObjects::Components::SelectKit.new(".category-chooser")
        end
      end

      def click_bulk_topics_confirm
        find("#bulk-topics-confirm").click
      end

      def click_dismiss_confirm
        find("#dismiss-read-confirm").click
      end

      def fill_in_close_note(message)
        find("#bulk-close-note").set(message)
      end

      def select_notification_level(level)
        find(".bulk-notification-list input[name='notification_level'][value='#{level}']").click
      end

      def has_category_badge?(category)
        within(MODAL_SELECTOR) do
          PageObjects::Components::CategoryBadge.new.find_for_category(category)
        end
      end

      def pin_in_category_until(value)
        pick_pin_date("#{MODAL_SELECTOR} .feature-section:first-of-type", value)
      end

      def click_pin_in_category
        find("#{MODAL_SELECTOR} .feature-section:first-of-type .btn-primary").click
      end

      def pin_globally_until(value)
        pick_pin_date("#{MODAL_SELECTOR} .feature-section:last-of-type", value)
      end

      def pick_pin_date(section, value)
        if SiteSetting.enable_new_select_controls
          return(
            PageObjects::Components::UiKit::DSelect.at(
              "#{section} .future-date-input .d-select",
            ).select_value(value)
          )
        end

        select = PageObjects::Components::SelectKit.new("#{section} .future-date-input-selector")
        select.expand
        select.select_row_by_value(value)
      end

      def click_pin_globally
        find("#{MODAL_SELECTOR} .feature-section:last-of-type .btn-primary").click
      end

      def has_pin_stats_text?(text)
        page.has_css?("#{MODAL_SELECTOR} .feature-section", text: text, normalize_ws: true)
      end

      def has_no_category_badge?(category)
        within(MODAL_SELECTOR) do
          has_no_css?(PageObjects::Components::CategoryBadge.new.category_selector(category))
        end
      end

      def has_errors?(text = nil)
        if text
          has_css?("#{MODAL_SELECTOR}__errors", text: text)
        else
          has_css?("#{MODAL_SELECTOR}__errors")
        end
      end
    end
  end
end
