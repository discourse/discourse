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

          selector = "[data-identifier='#{identifier}'][data-trigger]"
          return new("#{within} #{selector}", root_mode: true) if within

          new(selector, panel: "[data-identifier='#{identifier}'][data-content]")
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
            :icon,
            :selected_icon,
            :locked,
            :position,
            :set_size,
            keyword_init: true,
          )

        # One held chip, as `chips` reads it.
        Chip = Struct.new(:value, :name, :label, :locked, keyword_init: true)

        # The element that shows each message the open list can show, by kind.
        MESSAGES = {
          empty: ".d-select__empty",
          error: ".d-select__error",
          limit: ".d-select__limit",
          loading: ".d-select__loading-status",
          min_chars: ".d-select__min-chars",
          more_results: ".d-select__narrow",
          type_hint: ".d-select__type-hint",
        }.freeze

        # The name of an icon, or of the first icon inside a glyph, from its `d-icon-<name>` class.
        # An image glyph has none.
        ICON_NAME_JS = <<~'JS'
          (element) => {
            const icon = element?.matches(".d-icon") ? element : element?.querySelector(".d-icon");
            const name = [...(icon?.classList ?? [])].find((className) => className.startsWith("d-icon-"));
            return name ? name.slice("d-icon-".length) : null;
          }
        JS

        # The icon or glyph the trigger shows before its label: the select's own icon, or else the
        # held option's icon or glyph. Chips draw their own icons, which don't count.
        TRIGGER_ICON_JS = <<~'JS'
          (root) =>
            root.querySelector(".d-select__leading-icon") ??
            [...root.querySelectorAll(".d-select__selection-icon, .d-select__glyph")].find(
              (icon) => !icon.closest(".d-select__chip")
            ) ??
            null
        JS

        # Reads one row into an `Option`'s fields. Shared by `options` and the walk over a windowed
        # list, so both read a row the same way.
        READ_ROW_JS = <<~JS
          (row) => {
            const iconName = #{ICON_NAME_JS};
            const copy = row.cloneNode(true);
            copy
              .querySelectorAll('.d-select__option-description, .d-select__option-locked-hint, [aria-hidden="true"], svg')
              .forEach((part) => part.remove());
            const text = (element) => (element?.textContent ?? "").replace(/\\s+/g, " ").trim();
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
              icon: iconName(row.querySelector(".d-select__option-icon, .d-select__glyph")),
              selected_icon: iconName(row.querySelector("svg.d-select__option-selected-icon")),
              locked: row.classList.contains("--locked"),
              position: number("aria-posinset"),
              set_size: number("aria-setsize"),
            };
          }
        JS

        # The select's root element: the trigger, or a `DSelectList` itself.
        def root
          element = find(@root)
          return element unless @root_mode

          element.matches_css?(".d-select", wait: 0) ? element : element.ancestor(".d-select")
        end

        # Opens through the trigger itself rather than the query input — the `button` and
        # `static` variants have no input to click.
        def open_trigger
          return self if list?

          return self if @root_mode && root["aria-expanded"] == "true"

          # A closing select reports collapsed at once but keeps `-expanded` until its list is
          # removed. A click before then only joins that close.
          root.assert_matches_selector(":not(.-expanded)") if root["aria-expanded"] != "true"
          root.click
          self
        end

        # The element with the combobox role: a typeahead's input, or the root of a static
        # select. Raises when no element has the role, like the QUnit `combobox()`.
        def combobox
          return root if root.matches_css?("[role='combobox']", wait: 0)

          root.find("[role='combobox']")
        end

        # The field a search types into: a typeahead's input, a button select's panel search or a
        # list's filter. Raises when there is none, like the QUnit `searchField()`.
        def search_field
          field || find("#{linked_panel_selector} .d-select__filter")
        end

        def open
          if root.matches_css?(".--typeahead", wait: 0)
            # A typeahead as wide as its held value leaves its input no width until it opens,
            # so a user clicks the value instead.
            if page.evaluate_script("arguments[0].offsetWidth", controller).zero?
              root.find(".d-select__presentation").click
            else
              controller.click
            end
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

        def select(value)
          select_hook("value", value)
        end

        def select_by_name(name)
          select_hook("name", name)
        end

        # Picks the row at a position in the list, counting from 0.
        def select_by_index(index)
          select_hook("logical-index", index)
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

        # Types into the search field. A typeahead opens from the typing, like the QUnit
        # `search`; a select whose search field lives in its panel is opened first.
        def search(text)
          open_for_search
          search_field.fill_in(with: text.to_s)
          self
        end

        # Pastes `text` into the search field, the way a user's paste reaches the select's
        # parser. Opens the select first when its search field lives in its panel.
        def paste(text)
          open_for_search
          page.execute_script(<<~JS, search_field, text.to_s)
            const [field, text] = arguments;
            const clipboardData = new DataTransfer();
            clipboardData.setData("text/plain", text);
            field.dispatchEvent(
              new ClipboardEvent("paste", { bubbles: true, cancelable: true, clipboardData })
            );
          JS
          self
        end

        # Moves focus to the select's own input, or to its trigger when it has none.
        def focus
          controller.execute_script("this.focus()")
          self
        end

        def close
          return self if list?

          controller.send_keys(:escape) if root["aria-expanded"] == "true"
          page.assert_selector("#{root_selector}[aria-expanded='false']:not(.-expanded)")
          self
        end

        def clear
          root.find(".d-select__clear").click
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
          root["data-value"]
        end

        # The held name; a multi-select's names joined with commas.
        def name
          root["data-name"]
        end

        # The text each group header of the open list shows, in order. A read, like `options`.
        def group_headers
          require_open
          all(
            "#{linked_panel_selector} .d-select__group-header",
            minimum: 0,
            wait: 0,
          ).map { |header| header.text.gsub(/\s+/, " ").strip }
        end

        # The text the open list shows for the `kind` message, or nil when it shows none. A read,
        # like `options`.
        def message(kind)
          selector = message_selector(kind)
          require_open
          element = first(selector, minimum: 0, wait: 0)
          element && message_text(element)
        end

        # The text in the search field, "" when there is none. A read, like `options`.
        def query
          field&.value.to_s
        end

        # The search field's placeholder, or the trigger's placeholder text. A read.
        def placeholder
          input = root.first(".d-select__input, .d-select__filter", minimum: 0, wait: 0)
          return input["placeholder"].to_s if input

          shown = root.first(".d-select__placeholder", minimum: 0, wait: 0)
          shown ? shown.text.strip : ""
        end

        # The combobox's accessible name, as assistive technology computes it, with the app's
        # corrections, like the QUnit `accessibleName()`. A read.
        def accessible_name
          page.evaluate_async_script(<<~JS, named_control)
            const [element, done] = arguments;
            require("discourse/lib/load-accessible-name")
              .default()
              .then((name) => done(name(element)));
          JS
        end

        # Every listed row's value, walking a windowed list from top to bottom.
        def option_values
          walk_options.map(&:value)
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

        # The held label: the text a typeahead's input or the trigger shows. A multi-select holds
        # chips instead, so this raises there. Check them with `have_chips`.
        def has_label?(text)
          refuse_label_on_multiple
          page.has_css?(root_selector) { label == text.to_s }
        end

        def has_no_label?(text)
          refuse_label_on_multiple
          page.has_no_css?(root_selector) { label == text.to_s }
        end

        # The element that shows the held label, for checks on its own markup or position: a
        # typeahead's input, or the trigger's value or placeholder. Raises on a multi-select,
        # which holds chips instead. Waits for it, like `find`.
        def label_element
          refuse_label_on_multiple
          page.document.synchronize do
            label_node || raise(Capybara::ElementNotFound, "DSelect #{@root} shows no label")
          end
        end

        def has_placeholder?(text)
          page.has_css?(root_selector) { placeholder == text.to_s }
        end

        def has_no_placeholder?(text)
          page.has_no_css?(root_selector) { placeholder == text.to_s }
        end

        # Whether the trigger shows this caption before the held value.
        def has_caption?(text)
          page.has_css?("#{root_selector} .d-select__caption", exact_text: text.to_s)
        end

        def has_no_caption?
          page.has_no_css?("#{root_selector} .d-select__caption")
        end

        def has_accessible_name?(name)
          page.has_css?(root_selector) { accessible_name == name.to_s }
        end

        def has_no_accessible_name?(name)
          page.has_no_css?(root_selector) { accessible_name == name.to_s }
        end

        def has_clear?
          page.has_css?("#{root_selector} .d-select__clear")
        end

        def has_no_clear?
          page.has_no_css?("#{root_selector} .d-select__clear")
        end

        # Whether the trigger shows a caret, with this icon when given.
        def has_caret?(icon = nil)
          page.has_css?("#{root_selector} .d-select__caret#{icon && icon_class(icon)}")
        end

        def has_no_caret?
          page.has_no_css?("#{root_selector} .d-select__caret")
        end

        # The trigger's caret, for checks on its own markup, such as its turn. Waits for it, like
        # `find`.
        def caret_element
          find("#{root_selector} .d-select__caret")
        end

        # Whether the trigger shows this icon before its label: the select's own icon, or else
        # the held option's icon or glyph. A glyph counts by the icon inside it.
        def has_icon?(icon)
          page.has_css?(root_selector) { trigger_icon_name == icon.to_s }
        end

        # Whether the trigger shows no icon before its label. An image glyph has no icon name.
        def has_no_icon?
          page.has_css?(root_selector) { trigger_icon_name.nil? }
        end

        # The icon or glyph the trigger shows before its label, for checks on its own markup,
        # such as an image. Waits for it, like `find`.
        def icon_element
          page.document.synchronize do
            page.evaluate_script("(#{TRIGGER_ICON_JS})(arguments[0])", root) ||
              raise(Capybara::ElementNotFound, "DSelect #{@root} shows no icon")
          end
        end

        # Waits for the select to be disabled. Use `enabled?` for the negative.
        def disabled?
          page.has_css?(disabled_selector(true))
        end

        def enabled?
          page.has_css?(disabled_selector(false))
        end

        # Waits for the select to hold several values. Use `single?` for the negative.
        def multiple?
          page.has_css?(multiple_selector(true))
        end

        def single?
          page.has_css?(multiple_selector(false))
        end

        # Waits for an update to run, which the trigger shows with a spinner in place of its
        # caret. Raises on a list, which shows no pending update.
        def has_pending_update?
          refuse_pending_on_list
          page.has_css?("#{root_selector}[aria-busy='true']")
        end

        def has_no_pending_update?
          refuse_pending_on_list
          page.has_no_css?("#{root_selector}[aria-busy='true']")
        end

        # Whether a held value's chip is locked: marked locked, with no remove control a user can
        # still press.
        def has_locked_value?(value)
          page.has_css?(root_selector) { locked_values.include?(value.to_s) }
        end

        def has_no_locked_value?(value)
          page.has_css?(root_selector) { !locked_values.include?(value.to_s) }
        end

        # The held chips' values, in order.
        def has_chips?(*values)
          page.has_css?(root_selector) { chip_values == values.flatten.map(&:to_s) }
        end

        def has_no_chips?(*values)
          page.has_no_css?(root_selector) { chip_values == values.flatten.map(&:to_s) }
        end

        # Whether the select shows this count for the chips it hides, such as `+2`.
        def has_more_chips?(text)
          page.has_css?(more_chips_selector, exact_text: text.to_s)
        end

        def has_no_more_chips?
          page.has_no_css?(more_chips_selector)
        end

        # A held chip with this value.
        def has_chip?(value)
          chip_match?(:value, value)
        end

        def has_no_chip?(value)
          chip_match?(:value, value, negative: true)
        end

        # A held chip carrying this name, the label hook each chip carries.
        def has_chip_name?(name)
          chip_match?(:name, name)
        end

        def has_no_chip_name?(name)
          chip_match?(:name, name, negative: true)
        end

        # The held chips' names, in order.
        def has_chip_names?(*names)
          page.has_css?(root_selector) { chips.map(&:name) == names.flatten.map(&:to_s) }
        end

        def has_no_chip_names?(*names)
          page.has_no_css?(root_selector) { chips.map(&:name) == names.flatten.map(&:to_s) }
        end

        # Every listed row's value, in order, walking a windowed list from top to bottom.
        def has_options?(*values)
          require_open
          page.has_css?(root_selector) { option_values == values.flatten.map(&:to_s) }
        end

        def has_no_options?(*values)
          require_open
          page.has_no_css?(root_selector) { option_values == values.flatten.map(&:to_s) }
        end

        # Every listed row's label, in order, walking a windowed list from top to bottom.
        def has_option_labels?(*labels)
          require_open
          page.has_css?(root_selector) { walk_options.map(&:label) == labels.flatten.map(&:to_s) }
        end

        def has_no_option_labels?(*labels)
          require_open
          page.has_no_css?(root_selector) do
            walk_options.map(&:label) == labels.flatten.map(&:to_s)
          end
        end

        # Whether the open panel's row names, the label hook each row carries, are these, in order.
        def has_option_names?(*names)
          require_open
          page.has_css?(root_selector) { walk_options.map(&:name) == names.flatten.map(&:to_s) }
        end

        def has_no_option_names?(*names)
          require_open
          page.has_no_css?(root_selector) { walk_options.map(&:name) == names.flatten.map(&:to_s) }
        end

        # Whether the listed row with this value has exactly this description.
        def has_option_description?(value, text)
          description_match?(value, text.to_s)
        end

        # Whether the listed row with this value has no description, or, given `text`, isn't
        # described by it.
        def has_no_option_description?(value, text = nil)
          return description_match?(value, nil) if text.nil?
          description_match?(value, text.to_s, negative: true)
        end

        # Whether the listed row with this value draws this icon before its label. A glyph counts
        # by the icon inside it.
        def has_option_icon?(value, icon)
          icon_match?(value, icon)
        end

        # Whether the listed row with this value draws no icon. An image glyph has no icon name.
        def has_no_option_icon?(value)
          icon_match?(value, nil)
        end

        # Whether keyboard navigation is on the row with this value.
        def has_active_option?(value)
          option_match?("value", value, active: true)
        end

        def has_no_active_option?(value)
          option_match?("value", value, active: true, negative: true)
        end

        # Whether the open panel offers a create row, optionally for exactly `text`.
        def has_create_option?(text = nil)
          kind_match?("create", text)
        end

        def has_no_create_option?(text = nil)
          kind_match?("create", text, negative: true)
        end

        # Whether the open panel offers the none row, with exactly `label` when given.
        def has_none_option?(label = nil)
          require_open
          return kind_match?("none", nil) if label.nil?

          page.has_css?(kind_selector("none", nil), exact_text: label.to_s)
        end

        def has_no_none_option?
          kind_match?("none", nil, negative: true)
        end

        # Whether a divider sits right before the listed row for `value`. A row that isn't listed
        # fails this and its twin, so a check can't pass on the wrong value.
        def has_divider_before?(value)
          divider_match?(value, :before, true)
        end

        def has_no_divider_before?(value)
          divider_match?(value, :before, false)
        end

        # Whether a divider sits right after the listed row for `value`.
        def has_divider_after?(value)
          divider_match?(value, :after, true)
        end

        def has_no_divider_after?(value)
          divider_match?(value, :after, false)
        end

        # Whether the dividers sit right before exactly these rows, in order, walking a windowed
        # list.
        def has_dividers_before?(*values)
          require_open
          page.has_css?(root_selector) { rows_after_dividers == values.flatten.map(&:to_s) }
        end

        def has_no_dividers_before?(*values)
          require_open
          page.has_css?(root_selector) { rows_after_dividers != values.flatten.map(&:to_s) }
        end

        # Whether the open list draws no divider, walking a windowed list.
        def has_no_dividers?
          require_open
          page.has_css?(root_selector) { divided_values.none?(&:nil?) }
        end

        # Whether the open list's group headers show these texts, in order, walking a windowed
        # list.
        def has_group_headers?(*texts)
          require_open
          page.has_css?(root_selector) { walked_group_headers == texts.flatten.map(&:to_s) }
        end

        # Whether the open list has no group headers at all, walking a windowed list. Unlike
        # `has_no_options?`, it takes no texts.
        def has_no_group_headers?
          require_open
          page.has_css?(root_selector) { walked_group_headers.empty? }
        end

        # Whether the open list shows the `kind` message, with exactly `text` when given.
        def has_message?(kind, text = nil)
          selector = message_selector(kind)
          require_open
          page.has_css?(selector) { |element| text.nil? || message_text(element) == text.to_s }
        end

        def has_no_message?(kind)
          selector = message_selector(kind)
          require_open
          page.has_no_css?(selector)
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

        def has_selected_option?(value)
          option_match?("value", value, selected: true)
        end

        # Without a value, whether the open panel marks no option as the current selection.
        def has_no_selected_option?(value = nil)
          return option_match?("value", value, selected: true, negative: true) unless value.nil?

          require_open
          page.has_no_css?("#{linked_panel_selector} [role='option'][aria-selected='true']")
        end

        # The mounted rows of the open panel, in order. A read, not a check: it doesn't wait for
        # rows, so assert with the `has_` methods.
        def options
          require_open
          panel = find(linked_panel_selector)
          page
            .evaluate_script(
              "[...arguments[0].querySelectorAll('[role=\"listbox\"] [role=\"option\"][data-value]')].map(#{READ_ROW_JS})",
              panel,
            )
            .map { |row| Option.new(**row.transform_keys(&:to_sym)) }
        end

        # One mounted row by value, or nil.
        def option(value)
          options.find { |row| row.value == value.to_s }
        end

        # The mounted row for `value`, as an element, for checks on the row itself (its own
        # markup, full text or classes). Waits for it, like `find`. Compares the value
        # literally, so punctuation never becomes selector syntax.
        def option_element(value)
          require_open
          find(option_selector) { |row| row["data-value"] == value.to_s }
        end

        # The listed rows, in order, as elements, for checks on the markup each row draws. A read,
        # like `options`: on a windowed list, only the mounted rows.
        def option_elements
          require_open
          find(linked_panel_selector).all(
            "[role='listbox'] [role='option'][data-value]",
            minimum: 0,
            wait: 0,
          )
        end

        # The row that creates a value from the search, found by its kind, so a recipe that keys
        # the created value its own way needs no special lookup.
        def create_option_element
          require_open
          find("#{option_selector}.--create")
        end

        # The icon or glyph a listed row draws before its label, for checks on its own markup,
        # such as an image. Waits for it, like `find`.
        def option_icon_element(value)
          option_element(value).find(".d-select__option-icon, .d-select__glyph")
        end

        # A listed row's description, for checks on its own markup or position. Waits for it, like
        # `find`.
        def option_description_element(value)
          option_element(value).find(".d-select__option-description")
        end

        # The held chip for `value`, as an element, for checks on the chip's own markup. Waits
        # for it, like `find`. Use `have_no_chip` for absence.
        def chip_element(value)
          find(chip_selector) { |chip| chip["data-value"] == value.to_s }
        end

        # The held chips, in the order they are shown: the open panel's field or strip when the
        # select keeps them there, otherwise the trigger's own. A read, like `options`.
        def chips
          all("#{chip_selector}[data-value]", minimum: 0, wait: 0).map do |chip|
            label = chip.first(".d-select__chip-label, .d-select__strip-label", minimum: 0, wait: 0)
            Chip.new(
              value: chip["data-value"],
              name: chip["data-name"],
              label: (label || chip).text.strip,
              locked: locked_element?(chip),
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

        # The open panel, for checks on the list as a whole, such as its size or its scrolling. On
        # a list, the list itself.
        def panel_element
          find(in_open_panel(""))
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

        # Waits for a search field: a typeahead's input, or an open panel's filter.
        def has_search_field?
          page.has_css?(search_field_selector)
        end

        def has_no_search_field?
          page.has_no_css?(search_field_selector)
        end

        # Waits for the open list's footer. Its content is the call site's own, so check it through
        # `footer_element`.
        def has_footer?
          page.has_css?(in_open_panel(".d-select__footer"))
        end

        def has_no_footer?
          page.has_no_css?(in_open_panel(".d-select__footer"))
        end

        def footer_element
          find(in_open_panel(".d-select__footer"))
        end

        # Waits for the open list's header. Its content is the call site's own, so check it
        # through `list_header_element`.
        def has_list_header?
          page.has_css?(in_open_panel(".d-select__list-header"))
        end

        def has_no_list_header?
          page.has_no_css?(in_open_panel(".d-select__list-header"))
        end

        def list_header_element
          find(in_open_panel(".d-select__list-header"))
        end

        # Waits for the placeholder rows that stand in for the results while they load.
        def has_loading_list?
          page.has_css?(in_open_panel(".d-select__listbox.--loading"))
        end

        def has_no_loading_list?
          page.has_no_css?(in_open_panel(".d-select__listbox.--loading"))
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

        def in_panel(selector)
          return "#{root_selector} #{selector}" if list?

          return "#{linked_panel_selector} #{selector}" if @root_mode

          @panel ? "#{@panel} #{selector}" : selector
        end

        # Scoped to the listbox: markup in a :footer or :empty block may carry its own option role.
        def option_selector
          in_panel("[role='listbox'] [role='option']")
        end

        # Every listed row, walking a windowed list from top to bottom: slower than `options`,
        # which reads only the mounted rows.
        def walk_options
          walk_rows
            .select { |row| row["type"] == "option" }
            .map { |row| Option.new(**row.except("type").transform_keys(&:to_sym)) }
        end

        # Every row of the open list in order, walking a windowed list from top to bottom: each
        # option as `READ_ROW_JS` reads it, and each divider and group header, by its `type`.
        def walk_rows
          require_open
          panel = find(linked_panel_selector)
          # Walks every window in the browser: a round trip per window is too slow for long lists.
          page.evaluate_async_script(<<~JS, panel)
            const [panel, done] = arguments;
            const viewport = panel.querySelector(".d-virtual-list");
            const readRow = #{READ_ROW_JS};
            const shownText = (element) => {
              const copy = element.cloneNode(true);
              copy.querySelectorAll("[hidden]").forEach((part) => part.remove());
              return (copy.textContent ?? "").replace(/\\s+/g, " ").trim();
            };
            const readItem = (item) => {
              if (item.classList.contains("d-select__divider")) {
                return { type: "divider" };
              }
              if (item.classList.contains("d-select__group-header")) {
                return { type: "header", text: shownText(item) };
              }
              return { type: "option", ...readRow(item) };
            };
            const ITEMS = '[role="option"][data-value], .d-select__divider, .d-select__group-header';
            const rows = new Map();
            const finish = () => done([...rows].sort(([a], [b]) => a - b).map(([, row]) => row));
            // Returns how far to scroll so the last row of the run that starts in view comes to
            // the top, which skips no row. The list also keeps the held row mounted wherever it
            // scrolls, so a mounted row past a gap in the indexes is not part of that run.
            const collect = () => {
              const items = [...panel.querySelectorAll(ITEMS)].sort(
                (a, b) => a.dataset.index - b.dataset.index
              );
              for (const item of items) {
                rows.set(Number(item.dataset.index), readItem(item));
              }
              const bottom = viewport?.getBoundingClientRect().bottom ?? Infinity;
              let at = items.findLastIndex((item) => item.getBoundingClientRect().top < bottom);
              while (
                at >= 0 &&
                at + 1 < items.length &&
                Number(items[at + 1].dataset.index) === Number(items[at].dataset.index) + 1
              ) {
                at++;
              }
              const last = items[at];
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
        end

        # The open list's option values in order, with nil for each divider, walking a windowed
        # list. A divider only sits between two options, so its neighbours are the rows around it.
        def divided_values
          walk_rows
            .reject { |row| row["type"] == "header" }
            .map { |row| row["type"] == "divider" ? nil : row["value"] }
        end

        def divider_match?(value, side, expected)
          require_open
          page.has_css?(root_selector) do
            values = divided_values
            index = values.index(value.to_s)
            neighbour = side == :before ? index.to_i - 1 : index.to_i + 1
            found = neighbour >= 0 && neighbour < values.size && values[neighbour].nil?
            !index.nil? && found == expected
          end
        end

        def rows_after_dividers
          divided_values.each_cons(2).filter_map { |previous, row| row if previous.nil? && row }
        end

        def walked_group_headers
          walk_rows.select { |row| row["type"] == "header" }.map { |row| row["text"] }
        end

        # Persistent lists have no trigger to open.
        def list?
          root.matches_css?(".d-select.--list", wait: 0)
        end

        # `wait: 0` because it reads an already-resolved node, where waiting would only delay a
        # legitimate `false`. A list is multi unless its listbox allows one selection.
        def holds_several?
          if list?
            return(root.has_no_css?("[role='listbox']:not([aria-multiselectable='true'])", wait: 0))
          end

          root.matches_css?(".--multiple", wait: 0)
        end

        # The field a search types into, or nil: `search_field` without the wait.
        def field
          root.first(list? ? ".d-select__filter" : ".d-select__input", minimum: 0, wait: 0) ||
            first("#{linked_panel_selector} .d-select__filter", minimum: 0, wait: 0)
        end

        # The element that carries the select's role and accessible name, like the QUnit one.
        def named_control
          return root if root.matches_css?("[role='combobox']", wait: 0)

          root.first("[role='combobox']", minimum: 0, wait: 0) || field || root
        end

        # The held label: the text a typeahead's input or the trigger shows.
        def label
          node = label_node
          return node.value.to_s if node&.tag_name == "input"

          (node || root).text.strip
        end

        def label_node
          input = root.first(".d-select__input", minimum: 0, wait: 0)
          # A typeahead shows a `:selection` block's label beside its input until it is focused.
          presented = root.first(".d-select__presentation", minimum: 0, wait: 0)
          return input if input && !presented

          root.first(
            ".d-select__value, .d-select__presentation, .d-select__placeholder",
            minimum: 0,
            wait: 0,
          )
        end

        def refuse_pending_on_list
          return unless list?

          raise ArgumentError, "a list shows no pending update"
        end

        def refuse_label_on_multiple
          return unless holds_several?

          raise ArgumentError,
                "a multi-select holds chips, not one label; check them with have_chips"
        end

        # Whether the control a user would reach is disabled: a typeahead's input, or the root.
        def disabled_selector(disabled)
          input = disabled ? ":disabled" : ":enabled"
          root_state = disabled ? "[aria-disabled='true']" : ":not([aria-disabled='true'])"
          "#{root_selector} .d-select__input#{input}, " \
            "#{root_selector}:not(:has(.d-select__input))#{root_state}"
        end

        # A list says how many values it holds on its listbox, and a trigger with `--multiple`.
        def multiple_selector(multiple)
          listbox =
            multiple ? "[aria-multiselectable='true']" : ":not([aria-multiselectable='true'])"
          trigger = multiple ? ".--multiple" : ":not(.--multiple)"
          "#{root_selector}.--list [role='listbox']#{listbox}, " \
            "#{root_selector}:not(.--list)#{trigger}"
        end

        def message_selector(kind)
          shown = MESSAGES[kind.to_sym] or raise ArgumentError, "unknown message kind #{kind}"
          "#{linked_panel_selector} #{shown}"
        end

        # An error's text leaves out its retry button.
        def message_text(element)
          (element.first(".d-select__error-message", minimum: 0, wait: 0) || element).text.strip
        end

        def kind_selector(kind, text)
          "#{linked_panel_selector} [role='option'].--#{kind}#{text.nil? ? "" : hook_selector("value", text)}"
        end

        def kind_match?(kind, text, negative: false)
          require_open
          page.public_send(negative ? :has_no_css? : :has_css?, kind_selector(kind, text))
        end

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

        def locked_values
          chips.select(&:locked).map(&:value)
        end

        # A held chip or row is locked when it is marked locked and its remove control can't be
        # pressed. A chip shown only for display has no control at all.
        def locked_element?(element)
          return false unless element.matches_css?(".--locked", wait: 0)

          control =
            if element.matches_css?("[role='option']", wait: 0)
              element
            else
              element.first("button", minimum: 0, wait: 0)
            end
          control.nil? || control["aria-disabled"] == "true"
        end

        def press_remove(element, key, control = nil)
          if locked_element?(element)
            raise "#{key} is locked and can't be removed. Check it with have_locked_value."
          end

          (control ? element.find(control) : element).click
        end

        def chip_values
          chips.map(&:value)
        end

        def chip_match?(field, key, negative: false)
          matcher = negative ? :has_no_css? : :has_css?
          page.public_send(matcher, root_selector) { chips.any? { |chip| chip[field] == key.to_s } }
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
          ".d-select#{hook_selector("select-id", root["data-select-id"])}"
        end

        def chip_selector
          case open_panel && root["data-selection-removal"]
          when "strip"
            "#{linked_panel_selector} .d-select__strip-item"
          when "panel-chips"
            "#{linked_panel_selector} .d-select__chips.--field .d-select__chip"
          else
            "#{root_selector} .d-select__chip"
          end
        end

        def search_field_selector
          own = list? ? ".d-select__filter" : ".d-select__input"
          "#{root_selector} #{own}, #{linked_panel_selector} .d-select__filter"
        end

        def linked_panel_selector
          return root_selector if list?

          ".d-select__panel#{hook_selector("select-id", root["data-select-id"])}"
        end

        def open_for_value
          open_trigger unless root["aria-expanded"] == "true"
          page.assert_selector(linked_panel_selector)
        end

        # A typeahead opens from typing, like the QUnit helpers; a select whose search field
        # lives in its panel is opened first.
        def open_for_search
          open_for_value unless root.has_css?(".d-select__input", wait: 0)
        end

        # Row reads and checks need an open select, like the QUnit ones, so a check never
        # opens one and a negative check can't pass on a closed one.
        def in_open_panel(selector)
          require_open
          "#{linked_panel_selector} #{selector}".strip
        end

        def require_open
          return if page.has_css?(linked_panel_selector)

          raise Capybara::ExpectationNotMet,
                "DSelect #{root_selector} is closed; open it before reading or checking its options"
        end

        def controller
          field || root
        end

        def remove_by(hook, value)
          case root["data-selection-removal"]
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
          chip = root.find(".d-select__chip#{hook_selector(hook, value)}")
          press_remove(chip, value, ".d-select__chip-remove")
        end

        def remove_panel_chip_by(hook, value)
          open_for_value
          chip =
            find(in_panel(".d-select__chips.--field .d-select__chip#{hook_selector(hook, value)}"))
          press_remove(chip, value, ".d-select__chip-remove")
        end

        def remove_strip_item_by(hook, value)
          open_for_value
          item = find(in_panel(".d-select__strip-item#{hook_selector(hook, value)}"))
          press_remove(item, value, ".d-select__strip-remove")
        end

        def remove_selected_row_by(hook, value)
          open_for_value
          if root["data-selection-removal"] != "selected-rows"
            raise "selected-row removal requires a panel that lists held items only as selected rows"
          end
          panel = linked_panel_selector
          selector = "#{panel} [role='option'][aria-selected='true']#{hook_selector(hook, value)}"
          page.assert_selector(panel) { option_in_windows?(panel, selector) }
          press_remove(find(selector), value)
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

        def option_match?(
          hook,
          value,
          negative: false,
          disabled: false,
          selected: false,
          active: false
        )
          require_open
          panel = linked_panel_selector
          selector = "#{panel} [role='option'][data-value]#{hook_selector(hook, value)}"
          selector += "[aria-disabled='true']" if disabled
          selector += "[aria-selected='true']" if selected
          selector += ".--active" if active
          matcher = negative ? :has_no_css? : :has_css?
          page.public_send(matcher, panel) { option_in_windows?(panel, selector) }
        end

        def option_in_windows?(panel, selector, **filters)
          return true if page.has_css?(selector, wait: 0, **filters)

          each_option_window(panel) { page.has_css?(selector, wait: 0, **filters) }
        end

        # A row with a `text` description, or with none when `text` is nil, in any window.
        def description_match?(value, text, negative: false)
          require_open
          panel = linked_panel_selector
          row = "#{panel} [role='option'][data-value]#{hook_selector("value", value)}"
          matcher = negative ? :has_no_css? : :has_css?
          if text.nil?
            selector = "#{row}:not(:has(.d-select__option-description))"
            return page.public_send(matcher, panel) { option_in_windows?(panel, selector) }
          end
          page.public_send(matcher, panel) do
            option_in_windows?(panel, "#{row} .d-select__option-description", exact_text: text)
          end
        end

        # A row's icon is its own, or one inside its glyph. A row with no icon draws neither.
        def icon_match?(value, icon)
          require_open
          panel = linked_panel_selector
          row = "#{panel} [role='option'][data-value]#{hook_selector("value", value)}"
          selector =
            if icon.nil?
              "#{row}:not(:has(.d-select__option-icon, .d-select__glyph .d-icon))"
            else
              "#{row} .d-select__option-icon#{icon_class(icon)}, " \
                "#{row} .d-select__glyph .d-icon#{icon_class(icon)}"
            end
          page.has_css?(panel) { option_in_windows?(panel, selector) }
        end

        def icon_class(icon)
          ".d-icon-#{Capybara::Selector::CSS.escape(icon.to_s)}"
        end

        def trigger_icon_name
          page.evaluate_script("(#{ICON_NAME_JS})((#{TRIGGER_ICON_JS})(arguments[0]))", root)
        end

        # The hidden chip count sits in the trigger, or in the open panel's field.
        def more_chips_selector
          panel = open_panel ? ", #{linked_panel_selector} .d-select__chips-more" : ""
          "#{root_selector} .d-select__chips-more#{panel}"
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
