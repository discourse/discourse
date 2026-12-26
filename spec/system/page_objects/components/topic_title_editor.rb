# frozen_string_literal: true

module PageObjects
  module Components
    class TopicTitleEditor < Base
      def metadata_before_title?
        title = find("#topic-title h1, #topic-title #edit-title")
        metadata = find("#topic-title .topic-category, #topic-title .edit-category__wrapper")
        metadata.native.bounding_box["y"] < title.native.bounding_box["y"]
      end

      def fill_in_title(title)
        find(".edit-topic-title #edit-title").fill_in(with: title)
        self
      end

      def search_tags(name)
        filter = find(".edit-topic-title .mini-tag-chooser .filter-input")
        filter.click
        filter.fill_in(with: name)
      end

      def has_visible_border?(field)
        field.evaluate_script(<<~JS)
          (() => {
            const style = getComputedStyle(this);
            return parseFloat(style.borderTopWidth) > 0 &&
              style.borderTopColor !== "rgba(0, 0, 0, 0)";
          })()
        JS
      end

      def has_controls_within_viewport?
        has_css?(".edit-topic-title") { |editor| editor.evaluate_script(<<~JS) }
            Array.from(this.querySelectorAll("textarea, .select-kit-header, .edit-controls button")).every((control) => {
              const bounds = control.getBoundingClientRect();
              return bounds.left >= 0 && bounds.right <= window.innerWidth;
            })
          JS
      end

      def has_featured_link?
        has_css?(".edit-controls .remove-featured-link")
      end

      def has_title_direction?(direction)
        has_css?(".edit-title__wrapper.--private-message") do |wrapper|
          wrapper.evaluate_script(<<~JS) == [direction] * 3
            [
              getComputedStyle(this.querySelector("#edit-title")).direction,
              getComputedStyle(this.querySelector(".private-message-glyph-wrapper")).direction,
              getComputedStyle(this.querySelector(".expanding-text-area"), "::after").direction
            ]
          JS
        end
      end

      def has_visible_focus?
        has_css?("#edit-title:focus") { |title| title.evaluate_script(<<~JS) }
            (() => {
              const style = getComputedStyle(this);
              return style.boxShadow !== "none" ||
                (style.outlineStyle !== "none" && parseFloat(style.outlineWidth) > 0);
            })()
          JS
      end
    end
  end
end
