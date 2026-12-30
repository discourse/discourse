# frozen_string_literal: true

module PageObjects
  module Components
    class TopicQueryFilter < PageObjects::Components::Base
      INPUT = ".topic-query-filter__filter-term"
      TOKEN = ".filter-navigation-token"

      def fill_in(text, submit: true)
        input = page.find(INPUT)
        input.fill_in(with: text)
        input.send_keys(:enter) if submit
      end

      def switch_to_text
        page.find(".filter-navigation-builder__add").click
        page.find(".filter-navigation-builder__edit-as-text").click
      end

      def switch_to_builder
        page.find(".topic-query-filter__mode-toggle").click
      end

      def choose_filter(option)
        page.find(".filter-navigation-builder__add").click
        page.find(
          ".filter-navigation-builder__menu .filter-navigation__tip-item[data-filter='#{option}']",
        ).click
      end

      def add_filter(name, value, exclude: false)
        choose_filter("#{name}:")
        page.choose(I18n.t("js.filter.match_mode.exclude"), allow_label_click: true) if exclude
        page.find(".filter-navigation-token__editor-input").fill_in(with: value)
        within(".filter-navigation-token__editor [role=listbox]") do
          page.find(".filter-navigation__tip-name, .badge-category__name", exact_text: value).click
        end
      end

      def edit_filter(name, value)
        page.find("#{TOKEN}[data-filter='#{name}'] .filter-navigation-token__value").click
        input = page.find(".filter-navigation-token__editor-input")
        input.fill_in(with: value)
        input.send_keys(:enter)
      end

      def has_input_text?(text)
        page.has_field?(class: "topic-query-filter__filter-term", with: text)
      end

      # Matches the query rendered as tokens, e.g. after a page load.
      def has_query?(text)
        tokens = text.split

        page.has_css?(TOKEN, count: tokens.size) &&
          tokens.all? { |raw| page.has_css?("#{TOKEN}[data-token=#{raw.inspect}]") }
      end

      def has_token?(filter, text: nil)
        page.has_css?("#{TOKEN}[data-filter='#{filter}']", text: text)
      end

      def remove_token(filter)
        page.find("#{TOKEN}[data-filter='#{filter}'] .filter-navigation-token__remove").click
      end
    end
  end
end
