# frozen_string_literal: true

module PageObjects
  module Components
    module UiKit
      # Drives a ui-kit DSelect through its trigger and portaled panel.
      class DSelect < PageObjects::Components::Base
        # @param root [String] a CSS selector for the instance's `.d-select__trigger`.
        # @param panel [String, nil] a CSS selector for the instance's overlay. Without it
        #   panel lookups fall back to the whole document, which is only correct when a single
        #   overlay can be open at a time.
        # @param root_mode [Boolean] whether `root` may select the `.d-select` root or an element
        #   inside it, resolved to that root; `.at` sets it.
        def initialize(root, panel: nil, root_mode: false)
          @root = root
          @panel = panel
          @root_mode = root_mode
        end

        # Drives the select at or around root_selector, and finds its panel by data-select-id.
        def self.at(root_selector)
          new(root_selector, root_mode: true)
        end

        # Identifiers reach both CSS attribute selectors (single-quoted) and double-quoted JS
        # string literals, so anything outside this set could break either. Rejecting is better
        # than escaping: every real identifier is a slug, and a silently-mangled selector fails
        # as a confusing timeout rather than an error.
        SAFE_IDENTIFIER = /\A[-_a-zA-Z0-9]+\z/

        # Scopes an instance by the `@identifier` it passes to `DMenu`. float-kit stamps that
        # identifier on the trigger *and* on the portaled overlay — on desktop through
        # `DFloatBody`, on mobile through `DModal` — so the scope reaches both surfaces.
        #
        # Note this scopes *lookups*; it does not make every method mobile-capable. `open` still
        # clicks an input inside the trigger, which on mobile lives in the modal instead — use
        # `open_trigger` there.
        #
        # `within` narrows the trigger to one part of the page, for a call site that shows up more
        # than once. The panel is then found through the trigger's own link.
        def self.by_identifier(identifier, within: nil)
          unless SAFE_IDENTIFIER.match?(identifier)
            raise ArgumentError, "unsafe DSelect identifier: #{identifier.inspect}"
          end

          trigger = "[data-identifier='#{identifier}'][data-trigger]"
          return new("#{within} #{trigger}", root_mode: true) if within

          new(trigger, panel: "[data-identifier='#{identifier}'][data-content]")
        end

        # One listed row, as `options` and `option` read it.
        Option =
          Struct.new(
            :value,
            :name,
            :label,
            :description,
            :kind,
            :selected,
            :disabled,
            :active,
            :locked,
            :position,
            :set_size,
            keyword_init: true,
          )

        # One held chip, as `chips` reads it.
        Chip = Struct.new(:value, :name, :label, :locked, keyword_init: true)

        def trigger
          element = find(@root)
          return element unless @root_mode

          element.matches_css?(".d-select", wait: 0) ? element : element.ancestor(".d-select")
        end

        # Persistent lists have no trigger to open.
        def list?
          trigger.matches_css?(".d-select.--list", wait: 0)
        end

        # `wait: 0` for the same reason as `press_in_controller`: a predicate on an
        # already-resolved node, where waiting would only delay a legitimate `false`.
        def multiple?
          # A list is multi unless its listbox allows one selection.
          if list?
            return(
              trigger.has_no_css?("[role='listbox']:not([aria-multiselectable='true'])", wait: 0)
            )
          end

          trigger.matches_css?(".--multiple", wait: 0)
        end

        # Opens through the trigger itself rather than the query input — the `button` and
        # `static` variants have no input to click.
        def open_trigger
          return self if list?

          return self if @root_mode && trigger["aria-expanded"] == "true"

          trigger.click
          self
        end

        def input
          trigger.find(list? ? ".d-select__filter" : ".d-select__input")
        end

        def open
          if trigger.matches_css?(".--typeahead", wait: 0)
            input.click
          else
            open_trigger
          end
          self
        end

        # Waits for the select to be open. Use `closed?` for the negative: `not_to be_open`
        # waits out the whole timeout before it passes.
        def open?
          page.has_css?(expanded_selector("true"))
        end

        def closed?
          page.has_css?(expanded_selector("false"))
        end

        def in_panel(selector)
          return "#{root_selector} #{selector}" if list?

          return "#{linked_panel_selector} #{selector}" if @root_mode

          @panel ? "#{@panel} #{selector}" : selector
        end

        def select(value)
          select_hook("value", value)
        end

        def select_by_name(name)
          select_hook("name", name)
        end

        # Types `text` and picks the row that shows it. A multi-select stays open, so several calls
        # chain without reopening.
        def select_by_text(text)
          search(text)
          find("#{linked_panel_selector} [role='listbox'] [role='option']", text: text).click
          self
        end

        def select_none
          open_for_value
          find("#{linked_panel_selector} [role='option'].--none").click
          self
        end

        # Types `text` and picks the row that creates it.
        def select_create(text)
          search(text)
          find("#{linked_panel_selector} [role='option'].--create").click
          self
        end

        def search(text)
          open_for_value
          filter.fill_in(with: text.to_s)
          self
        end

        def close
          return self if list?

          controller.send_keys(:escape) if trigger["aria-expanded"] == "true"
          page.assert_selector("#{root_selector}[aria-expanded='false']")
          self
        end

        def clear
          trigger.find(".d-select__clear").click
          self
        end

        def remove(value)
          remove_by("value", value)
        end

        # Removes a held item by its label, for callers that know a tag's name but not its id.
        def remove_by_name(name)
          remove_by("name", name)
        end

        def value
          trigger["data-value"]
        end

        def option_values
          open_for_value
          panel = find(linked_panel_selector)
          # Walks every window in the browser: a round trip per window is too slow for long lists.
          values = page.evaluate_async_script(<<~JS, panel)
            const [panel, done] = arguments;
            const viewport = panel.querySelector(".d-virtual-list");
            const values = new Map();
            const finish = () => done([...values].sort(([a], [b]) => a - b).map(([, value]) => value));
            // Returns how far to scroll so the last row of the run that starts in view comes to
            // the top, which skips no row. The list also keeps the held row mounted wherever it
            // scrolls, so a mounted row past a gap in the indexes is not part of that run.
            const collect = () => {
              const options = [...panel.querySelectorAll('[role="option"][data-value]')].sort(
                (a, b) => a.dataset.index - b.dataset.index
              );
              for (const option of options) {
                values.set(Number(option.dataset.index), option.dataset.value);
              }
              const bottom = viewport?.getBoundingClientRect().bottom ?? Infinity;
              let at = options.findLastIndex((option) => option.getBoundingClientRect().top < bottom);
              while (
                at >= 0 &&
                at + 1 < options.length &&
                Number(options[at + 1].dataset.index) === Number(options[at].dataset.index) + 1
              ) {
                at++;
              }
              const last = options[at];
              const offset = last
                ? last.getBoundingClientRect().top - viewport?.getBoundingClientRect().top
                : 0;
              return Math.max(offset, 1);
            };
            const settle = () =>
              new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(resolve)));
            (async () => {
              if (!viewport) {
                collect();
                return finish();
              }
              viewport.scrollTop = 0;
              await settle();
              for (;;) {
                const before = viewport.scrollTop;
                viewport.scrollTop = before + collect();
                await settle();
                if (viewport.scrollTop === before) {
                  return finish();
                }
              }
            })();
          JS
          values
        end

        # The held value, joined with commas when there are several. An array is matched in
        # held order.
        def has_value?(value)
          page.has_css?("#{root_selector}#{hook_selector("value", joined(value))}")
        end

        def has_no_value?(value)
          page.has_no_css?("#{root_selector}#{hook_selector("value", joined(value))}")
        end

        def has_no_selection?
          has_value?("")
        end

        # The held label. Several labels match in any order, because labels resolve one by one.
        def has_name?(*names)
          page.has_css?(root_selector) { |element| names_match?(element, names) }
        end

        def has_no_name?(*names)
          page.has_no_css?(root_selector) { |element| names_match?(element, names) }
        end

        # Whether a held value shows as one that can't be removed, as a chip or strip item.
        def has_locked_value?(value)
          page.has_css?(locked_selector(value))
        end

        def has_no_locked_value?(value)
          page.has_no_css?(locked_selector(value))
        end

        # The held chips' values, in order.
        def has_chips?(*values)
          page.has_css?(root_selector) { chip_values == values.flatten.map(&:to_s) }
        end

        def has_no_chips?(*values)
          page.has_no_css?(root_selector) { chip_values == values.flatten.map(&:to_s) }
        end

        def has_option?(value)
          option_match?("value", value)
        end

        def has_no_option?(value)
          option_match?("value", value, negative: true)
        end

        def has_option_name?(name)
          option_match?("name", name)
        end

        def has_no_option_name?(name)
          option_match?("name", name, negative: true)
        end

        def has_disabled_option?(value)
          option_match?("value", value, disabled: true)
        end

        def has_no_disabled_option?(value)
          option_match?("value", value, disabled: true, negative: true)
        end

        # Whether the open panel marks the option labelled `name` as the current selection.
        def has_selected_option_name?(name)
          option_match?("name", name, selected: true)
        end

        def has_no_selected_option_name?(name)
          option_match?("name", name, selected: true, negative: true)
        end

        # Whether the open panel marks no option as the current selection.
        def has_no_selected_option?
          open_for_value
          page.has_no_css?("#{linked_panel_selector} [role='option'][aria-selected='true']")
        end

        # Scoped to the listbox: markup in a :footer or :empty block may carry its own option role.
        def option_selector
          in_panel("[role='listbox'] [role='option']")
        end

        # The mounted rows of the open panel, in order; none when it is closed. A read, not a
        # check: it doesn't wait, so assert with the `has_` methods.
        def options
          panel = first(linked_panel_selector, minimum: 0, wait: 0)
          return [] unless panel

          page
            .evaluate_script(<<~JS, panel)
            [...arguments[0].querySelectorAll('[role="listbox"] [role="option"][data-value]')].map((row) => {
              const copy = row.cloneNode(true);
              copy
                .querySelectorAll('.d-select__option-description, .d-select__option-locked-hint, [aria-hidden="true"], svg')
                .forEach((part) => part.remove());
              const text = (element) => (element?.textContent ?? "").replace(/\s+/g, " ").trim();
              const number = (name) => (row.hasAttribute(name) ? Number(row.getAttribute(name)) : null);
              const kind = ["none", "create"].find((name) => row.classList.contains(`--${name}`)) ??
                (row.matches(".--action-header, .--action-footer") ? "action" : "option");
              const description = row.querySelector(".d-select__option-description");
              return {
                value: row.dataset.value ?? "",
                name: row.dataset.name ?? "",
                label: text(copy),
                description: description ? text(description) : null,
                kind,
                selected: row.getAttribute("aria-selected") === "true",
                disabled: row.getAttribute("aria-disabled") === "true",
                active: row.classList.contains("--active"),
                locked: row.classList.contains("--locked"),
                position: number("aria-posinset"),
                set_size: number("aria-setsize"),
              };
            })
          JS
            .map { |row| Option.new(**row.transform_keys(&:to_sym)) }
        end

        # One mounted row by value, or nil.
        def option(value)
          options.find { |row| row.value == value.to_s }
        end

        # The held chips, in the order they are shown: the open panel's field or strip when the
        # select keeps them there, otherwise the trigger's own. A read, like `options`.
        def chips
          surface =
            case open_panel && trigger["data-selection-removal"]
            when "strip"
              "#{linked_panel_selector} .d-select__strip-item"
            when "panel-chips"
              "#{linked_panel_selector} .d-select__chips.--field .d-select__chip"
            else
              "#{root_selector} .d-select__chip"
            end
          all("#{surface}[data-value]", minimum: 0, wait: 0).map do |chip|
            label = chip.first(".d-select__chip-label, .d-select__strip-label", minimum: 0, wait: 0)
            Chip.new(
              value: chip["data-value"],
              name: chip["data-name"],
              label: (label || chip).text.strip,
              locked: chip.matches_css?(".--locked", wait: 0),
            )
          end
        end

        # Sends keys to the select's own input, or to its trigger when it has none.
        def press(*keys)
          controller.send_keys(*keys)
          self
        end

        # Whether focus rests on THIS instance's query input.
        #
        # A waiting matcher, not a `document.activeElement` sample. The component moves focus
        # from a runloop callback after the keystroke that triggers it, so reading once races
        # the very transition being asserted: it passes when the machine is idle and fails under
        # load, which is exactly the shape of an order-dependent flake.
        def input_focused?
          page.has_css?(owned_focus_selector(".d-select__input"))
        end

        # The waiting negative. `input_focused?` returning false costs a full timeout and cannot
        # tell "not yet" from "never", so asserting focus is elsewhere needs the absence matcher.
        def input_blurred?
          page.has_no_css?(owned_focus_selector(".d-select__input"))
        end

        def listbox
          find(in_panel("[role='listbox']"))
        end

        # Presence predicates for THIS instance's overlay. Asserting on a bare `[role='listbox']`
        # is both over-broad (any open panel satisfies it) and flaky in the negative direction,
        # since a document-wide `have_no_css` has to wait out every candidate.
        def has_listbox?
          page.has_css?(in_panel("[role='listbox']"))
        end

        def has_no_listbox?
          page.has_no_css?(in_panel("[role='listbox']"))
        end

        def option_count
          page.assert_selector(in_panel("[role='listbox'], .d-select__empty"))
          options.size
        end

        # The listbox is windowed by `DVirtualList`: only a slice of rows is mounted, so
        # counting `[role='option']` elements measures the window, not the list. The extent
        # reached is instead the highest absolute `data-index` currently mounted — scrolling
        # the window toward the end advances it.
        def max_loaded_index
          page.evaluate_script(<<~JS)
            (function () {
              const indices = [...document.querySelectorAll(#{option_selector.to_json})]
                .map((el) => Number(el.dataset.index))
                .filter((index) => Number.isInteger(index));
              return indices.length ? Math.max(...indices) : -1;
            })()
          JS
        end

        # Scrolls the listbox itself (never the page): scrolling the virtualized window toward
        # the end mounts the rows there. For a paginated source, reaching the end band also
        # trips the next fetch.
        def scroll_listbox_to_bottom
          page.execute_script(<<~JS)
            (function () {
              const list = document.querySelector(#{in_panel(".d-virtual-list").to_json});
              list.scrollTop = list.scrollHeight;
            })()
          JS
        end

        # The scroll offset of this instance's windowed viewport — the assertion that scrolling
        # stayed inside the listbox rather than moving the page.
        def list_scroll_top
          page.evaluate_script(<<~JS)
            (function () {
              const list = document.querySelector(#{in_panel(".d-virtual-list").to_json});
              return list ? list.scrollTop : null;
            })()
          JS
        end

        # Scrolls toward the end until the mounted extent reaches `target` (an absolute index)
        # or stops growing. Each scroll to the bottom advances the window onto deeper rows (for
        # a paginated source it also trips the next fetch); the window then jumps to the new
        # bottom, so the wait is for the reachable frontier to advance past where it was — not
        # for a specific index (that low index is above the new window). A step that fails to
        # advance the frontier ends the loop (the list end, or a source cap, was reached).
        def reveal_to_index(target, max_scrolls: 25)
          max_scrolls.times do
            before = max_loaded_index
            break if before >= target
            scroll_listbox_to_bottom
            advanced = false
            20.times do
              if max_loaded_index > before
                advanced = true
                break
              end
              sleep 0.1
            end
            break unless advanced
          end
          max_loaded_index
        end

        # A windowed keyboard jump reconciles asynchronously (scroll, then refocus on the next
        # runloop), so the active option moves a beat after the keystroke. Polls until the
        # active index changes away from `previous` and returns it, failing if it never moves.
        def active_index_after_change(previous, timeout: 5)
          deadline = Time.now + timeout
          loop do
            current = active_option_index
            return current if current && current != previous
            raise "the active option never moved from #{previous.inspect}" if Time.now > deadline
            sleep 0.05
          end
        end

        private

        # The elements this instance owns live in two disjoint subtrees: the host trigger, and
        # the portaled overlay. A focus predicate has to accept either, because the typeahead
        # input sits in the trigger on desktop and inside the modal on mobile.
        def owned_scopes
          [@root, @panel || (@root_mode ? linked_panel_selector : nil)].compact
        end

        # A selector matching `descendant:focus` in either subtree this instance owns, as a
        # single CSS list so one waiting matcher covers both.
        def owned_focus_selector(descendant)
          owned_scopes.map { |scope| "#{scope} #{descendant}:focus" }.join(", ")
        end

        # The absolute `data-index` of the option the combobox controller currently points at
        # via `aria-activedescendant`, or nil when the descendant is absent or not a mounted
        # option — the browser-truthful way to assert where a windowed keyboard jump landed.
        def active_option_index
          page.evaluate_script(<<~JS)
            (function () {
              const root = #{@root.to_json};
              const controller =
                document.querySelector(root + " [role='combobox']") ||
                document.querySelector(root + "[role='combobox']");
              const id = controller && controller.getAttribute("aria-activedescendant");
              const active = id && document.getElementById(id);
              if (!active || active.getAttribute("role") !== "option") {
                return null;
              }
              const index = Number(active.dataset.index);
              return Number.isInteger(index) ? index : null;
            })()
          JS
        end

        # A typeahead reports its state on its input; every other select on its trigger.
        def expanded_selector(state)
          "#{root_selector}:not(.--typeahead)[aria-expanded='#{state}'], " \
            "#{root_selector}.--typeahead .d-select__input[aria-expanded='#{state}']"
        end

        def joined(value)
          value.is_a?(Array) ? value.join(",") : value
        end

        def names_match?(element, names)
          return element["data-name"].to_s == names.first.to_s if names.size == 1

          element["data-name"].to_s.split(",").sort == names.flatten.map(&:to_s).sort
        end

        def locked_selector(value)
          locked = ".--locked#{hook_selector("value", value)} [aria-disabled='true'] .d-icon-lock"
          "#{root_selector} #{locked}, #{linked_panel_selector} #{locked}"
        end

        def chip_values
          chips.map(&:value)
        end

        def open_panel
          !list? && first(linked_panel_selector, minimum: 0, wait: 0)
        end

        def hook_selector(hook, value)
          string = value.to_s
          escaped = string.empty? ? "" : Capybara::Selector::CSS.escape(string)
          "[data-#{hook}=\"#{escaped}\"]"
        end

        def root_selector
          ".d-select#{hook_selector("select-id", trigger["data-select-id"])}"
        end

        def linked_panel_selector
          return root_selector if list?

          ".d-select__panel#{hook_selector("select-id", trigger["data-select-id"])}"
        end

        def open_for_value
          open_trigger unless trigger["aria-expanded"] == "true"
          page.assert_selector(linked_panel_selector)
        end

        def filter
          trigger.first(list? ? ".d-select__filter" : ".d-select__input", minimum: 0, wait: 0) ||
            find("#{linked_panel_selector} .d-select__filter")
        end

        def controller
          trigger.first(list? ? ".d-select__filter" : ".d-select__input", minimum: 0, wait: 0) ||
            first("#{linked_panel_selector} .d-select__filter", minimum: 0, wait: 0) || trigger
        end

        def remove_by(hook, value)
          case trigger["data-selection-removal"]
          when "trigger-chips"
            remove_trigger_chip_by(hook, value)
          when "panel-chips"
            remove_panel_chip_by(hook, value)
          when "strip"
            remove_strip_item_by(hook, value)
          when "selected-rows"
            remove_selected_row_by(hook, value)
          else
            raise "unknown selection removal model"
          end
          self
        end

        def remove_trigger_chip_by(hook, value)
          trigger.find(".d-select__chip#{hook_selector(hook, value)} .d-select__chip-remove").click
        end

        def remove_panel_chip_by(hook, value)
          open_for_value
          find(
            in_panel(
              ".d-select__chips.--field .d-select__chip#{hook_selector(hook, value)} .d-select__chip-remove",
            ),
          ).click
        end

        def remove_strip_item_by(hook, value)
          open_for_value
          find(
            in_panel(".d-select__strip-item#{hook_selector(hook, value)} .d-select__strip-remove"),
          ).click
        end

        def remove_selected_row_by(hook, value)
          open_for_value
          if trigger["data-selection-removal"] != "selected-rows"
            raise "selected-row removal requires a panel that lists held items only as selected rows"
          end
          panel = linked_panel_selector
          selector = "#{panel} [role='option'][aria-selected='true']#{hook_selector(hook, value)}"
          page.assert_selector(panel) { option_in_windows?(panel, selector) }
          find(selector).click
        end

        def select_hook(hook, value)
          open_for_value
          panel = linked_panel_selector
          # Rows of the previous search stay until its answer replaces them, so wait for that.
          list = "#{panel} [role='listbox']:not([aria-busy='true'])"
          selector = "#{list} [role='option'][data-value]#{hook_selector(hook, value)}"
          page.assert_selector(panel) { option_in_windows?(panel, selector) }
          find(selector).click
          self
        end

        def option_match?(hook, value, negative: false, disabled: false, selected: false)
          open_for_value
          panel = linked_panel_selector
          selector = "#{panel} [role='option'][data-value]#{hook_selector(hook, value)}"
          selector += "[aria-disabled='true']" if disabled
          selector += "[aria-selected='true']" if selected
          matcher = negative ? :has_no_css? : :has_css?
          page.public_send(matcher, panel) { option_in_windows?(panel, selector) }
        end

        def option_in_windows?(panel, selector)
          return true if page.has_css?(selector, wait: 0)

          each_option_window(panel) { page.has_css?(selector, wait: 0) }
        end

        # Start at the top so a previous lookup cannot hide earlier, unmounted rows.
        def each_option_window(panel)
          viewport = first("#{panel} .d-virtual-list", minimum: 0, wait: 0)
          scroll_window(viewport, reset: true) if viewport
          loop do
            return true if yield
            break unless viewport && scroll_window(viewport)
          end
          false
        end

        # Wait for scroll-driven rendering before inspecting the next window.
        def scroll_window(viewport, reset: false)
          page.evaluate_async_script(<<~JS, viewport, reset)
            const [viewport, reset, done] = arguments;
            const before = viewport.scrollTop;
            viewport.scrollTop = reset ? 0 : before + viewport.clientHeight;
            requestAnimationFrame(() => requestAnimationFrame(() => {
              done(viewport.scrollTop !== before);
            }));
          JS
        end
      end
    end
  end
end
