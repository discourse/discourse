# frozen_string_literal: true

module PageObjects
  module Components
    # Drives the rich `DSelect` examples on the styleguide select page.
    #
    # Every lookup that reaches into an open overlay is scoped by the example's `@identifier`
    # rather than by `[role='listbox']` alone: the overlay is portaled out of the example's
    # wrapper, so an unscoped query reads whichever panel happens to be open. `.d-select__filter`
    # is the sharpest case — every open `button`/`static` panel renders one.
    class SelectExamples < PageObjects::Components::Base
      EQUIPMENT = "[data-test-select-showcase='equipment']"
      RIDE_BAG = "[data-test-select-showcase='ride_bag']"
      RIDE_PACE = "[data-test-select-showcase='ride_pace']"

      def panel(identifier)
        "[data-identifier='sg-#{identifier}'][data-content]"
      end

      def has_resolved_equipment?(count:)
        has_css?("#{EQUIPMENT} .d-select__chip", count: count) &&
          has_css?("#{EQUIPMENT} .d-select__chip-label", text: "SEM-1") &&
          has_css?("#{EQUIPMENT} .d-select__chip-label", text: "Retired instrument")
      end

      # The chips wrap only because the control is width-constrained; this asserts the wrap by
      # comparing offsets rather than by measuring, so it stays true across themes.
      def equipment_chips_wrapped?
        page.evaluate_script(<<~JS)
          (() => {
            const chips = [
              ...document.querySelectorAll(
                "#{EQUIPMENT} .d-select__chip"
              ),
            ];
            return new Set(chips.map((chip) => chip.offsetTop)).size > 1;
          })()
        JS
      end

      def open_equipment
        find("#{EQUIPMENT} .d-select__input").click
      end

      def has_disabled_equipment?(name)
        has_css?("#{panel("equipment")} [role='option'][aria-disabled='true']", text: name)
      end

      def add_gear(name)
        find("#{RIDE_BAG} .d-select__trigger").click
        find("#{panel("ride-bag")} .d-select__filter").fill_in(with: name)
        find("#{panel("ride-bag")} [role='option']", text: "Add “#{name}”").click
      end

      def has_packed_gear?(name)
        has_css?("#{RIDE_BAG} .d-select__chip-label", text: name)
      end

      def ride_bag_expanded?
        find("#{RIDE_BAG} .d-select__trigger")["aria-expanded"] == "true"
      end

      def close_ride_bag
        page.send_keys(:escape)
      end

      def close_open_panel
        page.send_keys(:escape)
      end

      def open_computed_timezones
        find("[data-identifier='sg-content-computed'][data-trigger]").click
      end

      def move_computed_clock_near_next_minute
        page.execute_script(<<~JS)
          window.__selectExamplesOriginalDate = window.Date;
          const NativeDate = window.Date;
          const offset = 59_600 - (NativeDate.now() % 60_000);

          window.Date = class extends NativeDate {
            constructor(...args) {
              super(...(args.length ? args : [NativeDate.now() + offset]));
            }

            static now() {
              return NativeDate.now() + offset;
            }
          };
        JS
      end

      def computed_times
        all("#{panel("content-computed")} .select-examples__meta", minimum: 3).map(&:text)
      end

      def restore_computed_clock
        page.execute_script(<<~JS)
          if (window.__selectExamplesOriginalDate) {
            window.Date = window.__selectExamplesOriginalDate;
          }
        JS
      end

      def open_divided_timezones
        find("[data-identifier='sg-divided'][data-trigger]").click
      end

      def open_ride_pace
        find("#{RIDE_PACE} .d-select__trigger").click
      end

      def has_ride_pace_icons?
        return false unless has_css?("#{panel("ride-pace")} [role='option']", minimum: 1)

        page.evaluate_script(<<~JS)
          (() => {
            const options = [
              ...document.querySelectorAll(
                "#{panel("ride-pace")} [role='option']"
              ),
            ];
            return (
              options.length > 0 &&
              options.every((option) => option.querySelector(".d-icon"))
            );
          })()
        JS
      end

      def has_timezone_offset_badges?(minimum:)
        has_css?("#{panel("content-computed")} .select-examples__timezone-offset", minimum: minimum)
      end

      def has_no_timezone_clock_icons?
        has_no_css?("#{panel("content-computed")} .d-icon-clock")
      end

      def has_no_computed_dividers?
        has_no_css?("#{panel("content-computed")} .d-select__divider")
      end

      def has_timezone_dividers?(minimum:)
        has_css?("#{panel("divided")} .d-select__divider", minimum: minimum)
      end

      # No overlay anywhere on the page. Deliberately document-wide rather than scoped: the point
      # is that NOTHING is left open to sit on top of the next trigger.
      def has_no_open_panel?
        page.has_no_css?("#d-menu-portals [role='listbox']")
      end

      def open_pace_guide
        find("#{RIDE_PACE} .d-select__trigger").click
        find("#{panel("ride-pace")} [role='option']", text: "Pace guide").click
      end

      def has_ride_pace_selection?(name)
        has_css?("#{RIDE_PACE} .d-select__value", text: name)
      end

      def has_pace_guide_count?(count)
        has_css?(
          "#{RIDE_PACE} [data-test-ride-pace-event]",
          text: "The pace guide was opened #{count} time without changing the pace.",
        )
      end
    end
  end
end
