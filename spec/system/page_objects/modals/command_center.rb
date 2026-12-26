# frozen_string_literal: true

module PageObjects
  module Modals
    class CommandCenter < PageObjects::Modals::Base
      MODAL_SELECTOR = ".command-center-modal"

      def open_with_shortcut
        page.send_keys([SystemHelpers::PLATFORM_KEY_MODIFIER, "k"])
        self
      end

      def fill_query(query)
        find("#{MODAL_SELECTOR} .command-center__input").fill_in(with: query)
        self
      end

      # `append_query` and `replace_query` type with raw key presses and don't
      # wait for the client to settle, unlike `fill_query`. Use them while a
      # search request is held, otherwise the settle wait can block on it.
      def append_query(text)
        type_query(text, replace: false)
      end

      def replace_query(text)
        type_query(text, replace: true)
      end

      def press_arrow_down
        page.driver.with_browser_page do |browser_page|
          browser_page.locator("#{MODAL_SELECTOR} .command-center__input").press("ArrowDown")
        end
        self
      end

      def press_enter
        find("#{MODAL_SELECTOR} .command-center__input").send_keys(:enter)
        self
      end

      def hover_item(command_id)
        find("#{MODAL_SELECTOR} [data-command-id='#{command_id}']").hover
        self
      end

      def move_pointer_over_results
        find("#{MODAL_SELECTOR} .command-center__results").hover
        self
      end

      def has_item?(command_id)
        has_css?("#{MODAL_SELECTOR} [data-command-id='#{command_id}']")
      end

      def has_no_item?(command_id)
        has_no_css?("#{MODAL_SELECTOR} [data-command-id='#{command_id}']")
      end

      def has_selected_item?(command_id)
        has_css?("#{MODAL_SELECTOR} [data-command-id='#{command_id}'].is-selected")
      end

      def has_group?(group_key)
        has_css?("#{MODAL_SELECTOR} .command-center__group[data-group='#{group_key}']")
      end

      def item_ids
        page.evaluate_script(<<~JS)
          Array.from(
            document.querySelectorAll("#{MODAL_SELECTOR} .command-center__item"),
            (el) => el.dataset.commandId
          )
        JS
      end

      def group_keys
        page.evaluate_script(<<~JS)
          Array.from(
            document.querySelectorAll("#{MODAL_SELECTOR} .command-center__group"),
            (el) => el.dataset.group
          )
        JS
      end

      def item_top(command_id)
        page.evaluate_script(
          "document.querySelector('#{MODAL_SELECTOR} [data-command-id=\"#{command_id}\"]')?.getBoundingClientRect().top",
        )
      end

      private

      def type_query(text, replace:)
        page.driver.with_browser_page do |browser_page|
          browser_page.evaluate(<<~JS)
            (() => {
              const input = document.querySelector("#{MODAL_SELECTOR} .command-center__input");
              if (input) {
                input.focus();
                input.setSelectionRange?.(#{replace ? 0 : "input.value.length"}, input.value.length);
              }
            })()
          JS
          text.each_char { |char| browser_page.keyboard.press(char) }
        end
        self
      end
    end
  end
end
