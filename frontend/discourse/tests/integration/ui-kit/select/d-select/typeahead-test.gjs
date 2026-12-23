import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { getOwner } from "@ember/owner";
import {
  click,
  fillIn,
  find,
  findAll,
  focus,
  render,
  settled,
  setupOnerror,
  triggerEvent,
  triggerKeyEvent,
  waitFor,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { forceMobile } from "discourse/lib/mobile";
import { capabilities } from "discourse/services/capabilities";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import {
  DefaultHost,
  Host,
  ITEMS,
} from "discourse/tests/helpers/ui-kit/select/d-select-hosts";
import DSelect from "discourse/ui-kit/select/d-select";
import { selectOption } from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";

/** Spies on the a11y service's `announce` for the rest of the test. */
function spyAnnounce(context) {
  return sinon.spy(getOwner(context).lookup("service:a11y"), "announce");
}
module("Integration | ui-kit | select | DSelect | typeahead", function (hooks) {
  setupRenderingTest(hooks);

  test("the trigger is one combobox input field, present before opening, that never corrects what is typed", async function (assert) {
    await render(<template><Host /></template>);

    assert
      .dom("[role='combobox']")
      .exists("the trigger itself is the combobox input")
      .hasAttribute("aria-autocomplete", "list")
      .hasAttribute("autocapitalize", "off", "names keep their case")
      .hasAttribute("autocorrect", "off", "names are not corrected")
      .hasAttribute("spellcheck", "false", "names are not marked misspelt")
      .hasAttribute("aria-expanded", "false", "closed until opened")
      .hasAttribute(
        "aria-label",
        "Options",
        "the input has an accessible name"
      );
    assert
      .dom("[role='combobox']")
      .hasAttribute(
        "placeholder",
        "Pick one",
        "the input shows the placeholder"
      );
    assert.dom("[role='listbox']").doesNotExist("closed on render");
    assert
      .dom(".d-select__placeholder")
      .doesNotExist("no separate placeholder sits beside the input");

    const inputStyle = getComputedStyle(find("[role='combobox']"));
    assert.strictEqual(
      inputStyle.borderTopStyle,
      "none",
      "the inner input does not draw a second border"
    );
    assert.strictEqual(
      inputStyle.backgroundColor,
      "rgba(0, 0, 0, 0)",
      "the inner input does not draw a second background"
    );
    assert.strictEqual(
      inputStyle.marginBottom,
      "0px",
      "the inner input does not enlarge the composite field"
    );
  });

  test("the press that focuses the field selects the held label, and a later press leaves the caret", async function (assert) {
    await render(<template><DefaultHost @value={{2}} /></template>);
    const input = find("[role='combobox']");

    // A mouse press fires pointerdown before the focus; the click helper alone does not.
    await triggerEvent(input, "pointerdown");
    await click(input);
    assert.deepEqual(
      [input.selectionStart, input.selectionEnd],
      [0, "Banana".length],
      "the first press selects the label, so typing replaces it"
    );

    input.setSelectionRange(2, 2);
    await triggerEvent(input, "pointerdown");
    await click(input);
    assert.deepEqual(
      [input.selectionStart, input.selectionEnd],
      [2, 2],
      "a press in the focused field leaves the caret for editing"
    );
  });

  test("falls back to the label field when presentation blocks are omitted", async function (assert) {
    await render(<template><DefaultHost @value={{2}} /></template>);

    assert
      .dom("[role='combobox']")
      .hasValue("Banana", "the selected label is the input value");

    await focus("[role='combobox']");
    const input = find("[role='combobox']");
    assert.deepEqual(
      [input.selectionStart, input.selectionEnd],
      [0, 6],
      "focusing selects the fallback label"
    );

    await fillIn("[role='combobox']", "cherry");
    assert
      .dom("[role='option']")
      .exists({ count: 1 }, "the fallback input becomes the query")
      .hasText("Cherry pie", "options also fall back to the label field");

    await fillIn("[role='combobox']", "");
    assert
      .dom("[role='combobox']")
      .hasValue("", "an emptied query stays in editing mode");

    await triggerKeyEvent("[role='combobox']", "keydown", "Escape");
    assert
      .dom("[role='combobox']")
      .hasValue("Banana", "closing restores the selected label");
  });

  test("renders and selects a @valueField list that has no id field", async function (assert) {
    const items = [
      { slug: "apple", name: "Apple" },
      { slug: "banana", name: "Banana" },
    ];

    await render(
      <template>
        <DSelect @options={{items}} @value="banana" @valueField="slug" />
      </template>
    );

    assert
      .dom("[role='combobox']")
      .hasValue("Banana", "the id-less selection resolves via @valueField");

    await click("[role='combobox']");
    assert
      .dom("[role='option']")
      .exists({ count: 2 }, "both id-less rows render (keyed by @valueField)");
    assert
      .dom("[role='option'][aria-selected='true']")
      .hasText("Banana", "the row matching @value is flagged selected");
  });

  test("custom blocks override label-field fallbacks independently", async function (assert) {
    const items = [
      { id: 1, title: "First" },
      { id: 2, title: "Second" },
    ];

    await render(
      <template>
        <DSelect
          @labelField="title"
          @options={{items}}
          @texts={{hash placeholder="Pick one"}}
          @value={{1}}
        >
          <:selection as |option|><strong
            >{{option.record.title}}</strong></:selection>
        </DSelect>
      </template>
    );

    assert
      .dom(".d-select__presentation strong")
      .hasText("First", "the supplied selection block wins");

    await click("[role='combobox']");
    assert
      .dom("[role='option']")
      .exists({ count: 2 }, "the omitted item block uses the fallback")
      .hasText("First", "the fallback reads the custom label field");
  });

  test("emptying the query and closing restores the selection", async function (assert) {
    await render(
      <template>
        <Host @value={{1}} />
        <button class="outside" type="button">outside</button>
      </template>
    );

    await fillIn("[role='combobox']", "ban");
    await fillIn("[role='combobox']", "");
    assert
      .dom(".d-select__presentation")
      .doesNotExist("hidden while the field is focused");

    await triggerKeyEvent("[role='combobox']", "keydown", "Escape");
    assert
      .dom("[role='combobox']")
      .hasValue(
        "Apple",
        "closing restores the selected label in the focused input"
      );

    await focus(".outside");
    assert
      .dom(".d-select__presentation")
      .hasText("Apple", "leaving the field restores the custom resting markup");
  });

  test("a custom selection rests as described markup and shows the editable label whenever the field is focused", async function (assert) {
    await render(
      <template>
        <Host @value={{1}} />
        <button class="outside" type="button">outside</button>
      </template>
    );

    assert.dom(".d-select__presentation").hasText("Apple");
    assert
      .dom("[role='combobox']")
      .hasValue("", "the input is empty while at rest");

    // A `:selection` block empties the input at rest, so the span must describe the input or the
    // control reads as an empty combobox. Asserted against the span's real id, so a dangling
    // reference cannot pass.
    const presentation = find(".d-select__presentation");
    assert
      .dom("[role='combobox']")
      .hasAttribute(
        "aria-describedby",
        presentation.id,
        "the resting input points at the visible selection markup"
      );

    // Keyboard focus without opening gives the same state a click does, so Tab and click agree.
    await focus("[role='combobox']");
    assert
      .dom("[role='combobox']")
      .doesNotHaveAttribute(
        "aria-describedby",
        "the description drops away once the value is in the input"
      );
    assert
      .dom("[role='listbox']")
      .doesNotExist("focus alone does not open the menu");
    assert
      .dom(".d-select__presentation")
      .doesNotExist("the custom markup is hidden while the field is focused");
    const input = find("[role='combobox']");
    assert.dom(input).hasValue("Apple", "the label fills the input on focus");
    assert.deepEqual(
      [input.selectionStart, input.selectionEnd],
      [0, "Apple".length],
      "the label is selected so the first keystroke overtypes it"
    );

    // fillIn would overwrite the whole value, so overtype the selection by hand.
    input.setRangeText("ban", input.selectionStart, input.selectionEnd, "end");
    input.dispatchEvent(new InputEvent("input"));
    await settled();
    assert.dom("[role='option']").exists({ count: 1 }).hasText("Banana");

    await focus(".outside");
    assert.dom(".d-select__presentation").hasText("Apple");
  });

  // The press on the caret blurs a focused input, and that focus churn must not swallow the open.
  test("the caret opens the panel whether or not the input already has focus", async function (assert) {
    await render(
      <template>
        <Host />
        <button class="outside" type="button">outside</button>
      </template>
    );

    await click(".d-select__caret");
    assert
      .dom("[role='listbox']")
      .exists("cold: the caret opens a closed panel");

    await triggerKeyEvent("[role='combobox']", "keydown", "Escape");
    assert.dom("[role='listbox']").doesNotExist();
    assert
      .dom("[role='combobox']")
      .isFocused("Escape leaves focus in the input — the warm state");

    await click(".d-select__caret");
    assert
      .dom("[role='listbox']")
      .exists("warm: the caret still opens rather than doing nothing");
  });

  test("a select without a selection block needs no description", async function (assert) {
    await render(
      <template><DSelect @options={{ITEMS}} @value={{1}} /></template>
    );

    assert
      .dom("[role='combobox']")
      .hasValue("Apple", "the label is the input's own value")
      .doesNotHaveAttribute("aria-describedby");
  });

  test("clicking outside the field reverts a custom selection to its resting markup", async function (assert) {
    await render(
      <template>
        <Host @value={{1}} />
        <div class="outside">outside</div>
      </template>
    );

    await click("[role='combobox']");
    assert
      .dom(".d-select__presentation")
      .doesNotExist("the editable label shows while the field is active");

    // A pointer press on empty space outside the widget ends the interaction and restores the
    // custom markup, even though the browser would otherwise leave focus on the input.
    await triggerEvent(".outside", "pointerdown");
    assert
      .dom(".d-select__presentation")
      .hasText("Apple", "clicking outside restores the resting markup");
  });

  test("does not open on focus; opens on ArrowDown, on click, and on typing", async function (assert) {
    await render(<template><Host /></template>);

    await focus("[role='combobox']");
    assert.dom("[role='listbox']").doesNotExist("bare focus never opens");

    await triggerKeyEvent("[role='combobox']", "keydown", "ArrowDown");
    assert.dom("[role='listbox']").exists("ArrowDown opens");
    assert.dom("[role='combobox']").hasAttribute("aria-expanded", "true");

    await triggerKeyEvent("[role='combobox']", "keydown", "Escape");
    assert.dom("[role='listbox']").doesNotExist("Escape closes");

    await click("[role='combobox']");
    assert.dom("[role='listbox']").exists("click opens");
  });

  test("typing filters, and the query drives the list", async function (assert) {
    await render(<template><Host /></template>);

    await fillIn("[role='combobox']", "ban");
    assert.dom("[role='listbox']").exists("typing opens the list");
    assert.dom("[role='option']").exists({ count: 1 });
    assert.dom("[role='option']").hasText("Banana");

    // A term with a space must filter (the space isn't swallowed by keyboard nav).
    await fillIn("[role='combobox']", "cherry p");
    assert.dom("[role='option']").hasText("Cherry pie");
  });

  test("auto-highlights the first match and re-seeds as the query changes", async function (assert) {
    await render(<template><Host /></template>);

    await fillIn("[role='combobox']", "a");
    const active = document.querySelector("[role='option'].--active");
    assert.dom(active).hasText("Apple", "the first match is highlighted");
    assert
      .dom("[role='combobox']")
      .hasAttribute(
        "aria-activedescendant",
        active.id,
        "aria-activedescendant points at the highlighted option"
      );

    await fillIn("[role='combobox']", "cherry");
    assert
      .dom("[role='option'].--active")
      .hasText("Cherry pie", "the highlight re-seeds to the new first match");
  });

  test("turning @multiple off keeps a single held value as the label", async function (assert) {
    class FlipHost extends Component {
      @tracked multiple = true;

      @action
      flip() {
        this.multiple = false;
      }

      <template>
        <button
          class="flip"
          type="button"
          {{on "click" this.flip}}
        >flip</button>
        <DSelect
          @identifier="test-select"
          @multiple={{this.multiple}}
          @options={{ITEMS}}
          @value={{array 2}}
        />
      </template>
    }

    await render(<template><FlipHost /></template>);
    await click(".flip");

    assert
      .dom("[role='combobox']")
      .hasValue("Banana", "the input shows the held value's label");
  });

  test("auto-highlight skips a disabled first match", async function (assert) {
    const items = [
      selectOption({ id: 1, name: "Apple" }, { disabled: true }),
      { id: 2, name: "Apricot" },
    ];

    await render(
      <template>
        <DSelect @identifier="test-select" @options={{items}} />
      </template>
    );
    await fillIn("[role='combobox']", "ap");

    assert
      .dom("[role='option'].--active")
      .hasText("Apricot", "the first enabled match is highlighted");
  });

  // Pressing the label or the caret blurs the input without moving focus anywhere, and the
  // menu must survive that. Only focus that lands outside the widget closes it.
  test("focus leaving the input closes the menu only when it lands outside the widget", async function (assert) {
    await render(
      <template>
        <button class="outside-btn" type="button">outside</button>
        <Host />
      </template>
    );
    await click("[role='combobox']");

    await triggerEvent("[role='combobox']", "focusout", {
      relatedTarget: null,
    });
    assert
      .dom("[role='listbox']")
      .exists("a blur with no focus target keeps the menu open");

    await triggerEvent("[role='combobox']", "focusout", {
      relatedTarget: find(".outside-btn"),
    });
    assert
      .dom("[role='listbox']")
      .doesNotExist("focus moving to an outside control closes the menu");
  });

  // Pressing an option must not blur the input that holds focus (the typeahead's field or the
  // button panel's filter), or the menu closes before the click lands.
  test("pressing an option or the panel's text keeps focus on the input that holds it", async function (assert) {
    const press = (selector) => {
      const event = new MouseEvent("mousedown", {
        bubbles: true,
        cancelable: true,
      });
      find(selector).dispatchEvent(event);
      return event.defaultPrevented;
    };

    await render(<template><Host /></template>);
    await click("[role='combobox']");
    assert.true(
      press("[role='option']"),
      "the typeahead cancels the focus change"
    );
    await fillIn("[role='combobox']", "zzz");
    assert.true(press(".d-select__empty"), "so does the panel's text");

    await render(<template><Host @variant="button" /></template>);
    await click(".d-select__trigger");
    assert.true(
      press("[role='option']"),
      "so does the button variant's panel input"
    );
    assert.true(
      press(".d-select__panel .d-virtual-list"),
      "and a press on the list's blank space"
    );
    assert.false(
      press(".d-select__panel .d-select__filter"),
      "a press in the panel's search still places the caret"
    );
  });

  // Firefox gives assistive technology each option's states as they were when the option was
  // rendered, so an option aria-activedescendant reaches later is never focusable there, and a
  // screen reader says no selected or not selected state while arrowing. Every browser gets the
  // same markup, so this runs in any of them.
  test("the options a field drives are focusable from the start without becoming tab stops", async function (assert) {
    const tabIndexes = () =>
      findAll("[role='option']").map((option) =>
        option.getAttribute("tabindex")
      );

    for (const variant of ["typeahead", "button", "static"]) {
      await render(<template><Host @variant={{variant}} /></template>);
      await dSelect().open();
      assert.deepEqual(
        tabIndexes(),
        ["-1", "-1", "-1"],
        `${variant}: every option is focusable as it renders`
      );

      await dSelect().press("ArrowDown");
      assert.deepEqual(
        tabIndexes(),
        ["-1", "-1", "-1"],
        `${variant}: moving the highlight makes no option a tab stop`
      );
      assert.strictEqual(
        document.activeElement.getAttribute("aria-activedescendant"),
        find("[role='option'].--active").id,
        `${variant}: focus stays on the field that drives the highlight`
      );

      const press = new MouseEvent("mousedown", {
        bubbles: true,
        cancelable: true,
      });
      find("[role='option']").dispatchEvent(press);
      assert.true(
        press.defaultPrevented,
        `${variant}: a press on an option still keeps focus in the field`
      );
    }
  });

  test("Enter (without an ArrowDown) and a pointer click select an option and close", async function (assert) {
    for (const [name, pick] of [
      [
        "Enter",
        async () => {
          await fillIn("[role='combobox']", "app");
          await triggerKeyEvent("[role='combobox']", "keydown", "Enter");
        },
      ],
      [
        "pointer",
        async () => {
          await click("[role='combobox']");
          await click("[role='option'][aria-selected='false']");
        },
      ],
    ]) {
      await render(<template><Host /></template>);
      await pick();

      assert
        .dom("[role='listbox']")
        .doesNotExist(`${name}: selecting closes the menu`);
      assert
        .dom("[role='combobox']")
        .hasValue(
          "Apple",
          `${name}: the chosen option fills the focused input`
        );
    }
  });

  test("focus stays in the input while navigating with the arrows", async function (assert) {
    await render(<template><Host /></template>);
    await fillIn("[role='combobox']", "");
    await triggerKeyEvent("[role='combobox']", "keydown", "ArrowDown");

    assert.strictEqual(
      document.activeElement.getAttribute("role"),
      "combobox",
      "the input keeps focus during navigation (active mode)"
    );
  });

  test("Escape resets the query so the next open starts clean", async function (assert) {
    await render(<template><Host /></template>);
    await fillIn("[role='combobox']", "ban");
    assert.dom("[role='option']").exists({ count: 1 });

    await triggerKeyEvent("[role='combobox']", "keydown", "Escape");
    await click("[role='combobox']");

    assert.dom("[role='combobox']").hasValue("", "the query was reset");
    assert.dom("[role='option']").exists({ count: 3 }, "the full list is back");
  });

  test("moving focus to another field (Tab-out) or clicking a non-focusable element outside closes it", async function (assert) {
    for (const [name, leave] of [
      // Focus moving to a focusable element outside the widget closes it. (A bare blur with
      // no outside focus target does not.)
      ["Tab-out", () => focus(".outside-field")],
      // Click-outside listens for a document pointerdown, not click.
      ["click-outside", () => triggerEvent(".outside-text", "pointerdown")],
    ]) {
      await render(
        <template>
          <Host />
          <button class="outside-field" type="button">outside</button>
          <div class="outside-text">outside</div>
        </template>
      );
      await click("[role='combobox']");
      assert.dom("[role='listbox']").exists(`${name}: the menu is open`);

      await leave();
      assert.dom("[role='listbox']").doesNotExist(`${name}: closes`);
    }
  });

  test("the caret opens the list and focuses the input, and closes the open list", async function (assert) {
    await render(<template><Host @value={{1}} /></template>);
    assert.dom(".d-select__presentation").hasText("Apple");

    await click(".d-select__caret");
    assert.dom("[role='listbox']").exists("clicking the caret opens the menu");
    assert.strictEqual(
      document.activeElement.getAttribute("role"),
      "combobox",
      "focus lands in the query input"
    );

    await click(".d-select__caret");
    assert
      .dom("[role='listbox']")
      .doesNotExist("clicking the caret again closes the list");
    assert.strictEqual(
      document.activeElement.getAttribute("role"),
      "combobox",
      "focus stays in the query input"
    );

    await click("[role='combobox']");
    assert.dom("[role='listbox']").exists("clicking the input opens the list");
    await click("[role='combobox']");
    assert
      .dom("[role='listbox']")
      .exists("clicking the input of an open list keeps it open");
  });

  test("a preset value resolves to its label and marks its option aria-selected", async function (assert) {
    await render(<template><Host @value={{2}} /></template>);
    assert
      .dom(".d-select__presentation")
      .hasText("Banana", "the saved id resolves from the client list");

    await render(<template><Host @value={{1}} /></template>);
    await click("[role='combobox']");
    assert
      .dom("[role='option'][aria-selected='true']")
      .hasText("Apple", "the current value's option is aria-selected");
  });

  // The empty state's text names the query, so it changes on every keystroke that still matches
  // nothing. A live region there would speak each change itself, cut off by the next keystroke,
  // ahead of the announcement that reports the settled query.
  test("the empty state is not a live region, and never a role=alert", async function (assert) {
    await render(<template><Host /></template>);
    await fillIn("[role='combobox']", "zzzz");

    assert
      .dom(".d-select__empty")
      .exists("the empty state is shown")
      .doesNotHaveAttribute("role", "it has no live role")
      .doesNotHaveAttribute("aria-live", "and is not a live region");
    assert.strictEqual(
      find(".d-select__empty").closest(
        "[aria-live], [role='status'], [role='alert'], [role='log']"
      ),
      null,
      "nor inside one"
    );
    assert
      .dom("[role='alert']")
      .doesNotExist("counts/empties are announced politely, never assertively");
  });

  // A seeded row is announced with its position in the set, so a count fired at the same moment
  // competes with it and assistive tech speaks one and drops the other.
  test("opening does not announce a count when it seeds a cursor", async function (assert) {
    const announce = spyAnnounce(this);

    await render(<template><Host @variant="static" /></template>);
    await click("[role='combobox']");

    assert
      .dom("[role='option'].--active")
      .exists("opening seeds the cursor on a row");
    assert.strictEqual(
      announce.withArgs(sinon.match(/result/), "polite").callCount,
      0,
      "the row's own position carries the count, so nothing is announced over it"
    );
  });

  test("opening announces the count when no cursor is seeded", async function (assert) {
    const announce = spyAnnounce(this);

    await render(<template><Host @variant="button" /></template>);
    await click(".d-select__trigger");

    assert
      .dom("[role='option'].--active")
      .doesNotExist("the button variant waits for the reader to move");
    assert.strictEqual(
      announce.withArgs(sinon.match(/result/), "polite").callCount,
      1,
      "with no row spoken, the count is the only thing describing the list"
    );
  });

  test("a touch screen reader's open announces the count, since it seeds no cursor", async function (assert) {
    sinon.stub(capabilities, "isIOS").value(true);
    const announce = spyAnnounce(this);

    await render(<template><Host /></template>);
    find("[role='combobox']").dispatchEvent(
      new MouseEvent("click", { bubbles: true, cancelable: true, detail: 0 })
    );
    await settled();

    assert
      .dom("[role='option'].--active")
      .doesNotExist("the reader's own cursor walks the rows");
    assert.strictEqual(
      announce.withArgs(sinon.match(/result/), "polite").callCount,
      1,
      "the count describes the list it opened onto"
    );
  });

  // The same collision as opening: a query change re-seeds the cursor, so the new first match
  // announces itself with its own position.
  test("narrowing does not announce a count when it moves the cursor", async function (assert) {
    const announce = spyAnnounce(this);

    await render(<template><Host /></template>);
    await click("[role='combobox']");
    announce.resetHistory();

    await fillIn("[role='combobox']", "an");

    assert
      .dom("[role='option'].--active")
      .hasText("Banana", "the match is the cursor's new home")
      .hasAttribute("aria-posinset", "1")
      .hasAttribute("aria-setsize", "1", "and it carries the set size itself");
    assert.strictEqual(
      announce.withArgs(sinon.match(/result/), "polite").callCount,
      0,
      "the row describes the narrowed set, so no count is announced over it"
    );
  });

  // Narrowing that keeps the cursor on the same row re-reads nothing, though its position changed.
  // Dropping and restoring aria-activedescendant makes the reader announce it again.
  test("narrowing that leaves the cursor put asks for the row again", async function (assert) {
    const announce = spyAnnounce(this);

    await render(<template><Host /></template>);
    await click("[role='combobox']");

    const input = find("[role='combobox']");
    assert
      .dom(input)
      .hasAttribute("aria-activedescendant", /.+/, "opening seeds the cursor");

    // The restore lands within the runloop `fillIn` awaits, so the attribute is back by the time
    // any assertion runs. Only a mutation record can show it was ever gone: a `null` oldValue on
    // a set means the attribute was absent immediately before it.
    const cleared = [];
    const observer = new MutationObserver((records) => {
      for (const record of records) {
        if (record.oldValue === null) {
          cleared.push(record);
        }
      }
    });
    observer.observe(input, {
      attributes: true,
      attributeOldValue: true,
      attributeFilter: ["aria-activedescendant"],
    });

    const before = input.getAttribute("aria-activedescendant");
    await fillIn("[role='combobox']", "a");
    observer.disconnect();

    assert
      .dom("[role='option'].--active")
      .hasText("Apple", "the same row is still the cursor's home")
      .hasAttribute("aria-setsize", "2", "in a set that just changed size");
    assert.strictEqual(
      input.getAttribute("aria-activedescendant"),
      before,
      "and the cursor is pointing at it again once the dust settles"
    );
    assert.strictEqual(
      cleared.length,
      1,
      "the cursor was dropped and restored, so the row is read again"
    );
    assert.strictEqual(
      announce.withArgs(sinon.match(/result/), "polite").callCount,
      0,
      "the row reports the new set, so no count is announced over it"
    );
  });

  // A new query that lands on the set it already had still answers, or the reader can't tell the
  // search ran. The cursor stayed on its row, so the row is read again with its "N of M".
  test("a new query with unchanged results reads the active row again", async function (assert) {
    const announce = spyAnnounce(this);

    await render(<template><Host /></template>);
    await click("[role='combobox']");

    await fillIn("[role='combobox']", "an");
    const active = find("[role='option'].--active");
    const input = find("[role='combobox']");
    const pointedAt = input.getAttribute("aria-activedescendant");
    // Only the second query is under test; the first one legitimately reports itself.
    announce.resetHistory();

    // Counting mutations would prove nothing: the roving modifier re-asserts the same id on every
    // query, and re-asserting an unchanged value is the no-op that leaves this case silent. A
    // `null` oldValue is the thing to look for — it means the attribute was absent just before,
    // which only a deliberate drop-and-restore does.
    let cursorDropped = 0;
    const observer = new MutationObserver((records) => {
      for (const record of records) {
        if (record.oldValue === null) {
          cursorDropped++;
        }
      }
    });
    observer.observe(input, {
      attributes: true,
      attributeOldValue: true,
      attributeFilter: ["aria-activedescendant"],
    });

    await fillIn("[role='combobox']", "ana");
    observer.disconnect();

    assert.strictEqual(
      find("[role='option'].--active"),
      active,
      "the same row still holds the cursor"
    );
    assert.strictEqual(
      input.getAttribute("aria-activedescendant"),
      pointedAt,
      "pointing where it already pointed"
    );
    assert.true(cursorDropped > 0, "the row is read again");
    assert.strictEqual(
      announce.withArgs(sinon.match(/result/), "polite").callCount,
      0,
      "and no count is announced over it"
    );
  });

  test("an empty result set is announced politely, not left to role=status", async function (assert) {
    const announce = spyAnnounce(this);

    await render(<template><Host /></template>);
    await fillIn("[role='combobox']", "a");
    await fillIn("[role='combobox']", "zzzz");

    assert.strictEqual(
      announce.withArgs(
        i18n("d_select.no_results_for", { query: "zzzz" }),
        "polite"
      ).callCount,
      1,
      "landing on no matches announces through the a11y service"
    );

    await fillIn("[role='combobox']", "ban");
    // Recovering from empty remounts the listbox and seeds a cursor, so the match reaches the
    // reader as the row itself — "Banana, 1 of 1" — rather than as a count announced over it.
    assert
      .dom("[role='option'].--active")
      .hasAttribute("aria-posinset", "1")
      .hasAttribute(
        "aria-setsize",
        "1",
        "the match describes itself and its set"
      );
    assert.strictEqual(
      announce.withArgs(i18n("d_select.results_count", { count: 1 }), "polite")
        .callCount,
      0,
      "recovery is carried by the row, not by a count over it"
    );

    await fillIn("[role='combobox']", "zzzz");
    assert.strictEqual(
      announce.withArgs(
        i18n("d_select.no_results_for", { query: "zzzz" }),
        "polite"
      ).callCount,
      2,
      "re-entering the empty state announces again"
    );
  });

  // `DAsyncContent` reports `mode: "content"` for both the resolved and the retained-pending
  // phase, so the empty node stays mounted across two successive empty queries. A
  // `didInsert`-only announcement announces the first and is then silent forever; only the
  // `didUpdate` on the resolved filter catches the second.
  test("a second empty query re-announces even though the empty node never remounts", async function (assert) {
    const announce = spyAnnounce(this);

    await render(<template><Host /></template>);

    await fillIn("[role='combobox']", "zzzz");
    const emptyNode = find(".d-select__empty");

    await fillIn("[role='combobox']", "yyyy");

    assert.strictEqual(
      find(".d-select__empty"),
      emptyNode,
      "the empty node is the same element across both queries (no remount to ride on)"
    );
    assert.deepEqual(
      ["zzzz", "yyyy"].map(
        (query) =>
          announce.withArgs(
            i18n("d_select.no_results_for", { query }),
            "polite"
          ).callCount
      ),
      [1, 1],
      "each empty query announces its own result"
    );
  });

  test("the empty state names the query, even one that looks like a placeholder, says only that nothing was found without one, and passes the query to a noResults function", async function (assert) {
    const announce = spyAnnounce(this);

    await render(<template><Host /></template>);
    await fillIn("[role='combobox']", "zz%{z");

    const message = i18n("d_select.no_results_for", { query: "zz%{z" });
    assert
      .dom(".d-select__empty")
      .hasText(message, "the drawn text names the query");
    assert.strictEqual(
      announce.withArgs(message, "polite").callCount,
      1,
      "and so does the announcement"
    );

    const options = [];
    await render(<template><DSelect @options={{options}} /></template>);
    await dSelect(".d-select").open();
    assert.dom(".d-select__empty").hasText(i18n("d_select.no_results"));

    const noResults = ({ query }) => `Nothing like ${query}`;
    await render(
      <template>
        <DSelect @options={{ITEMS}} @texts={{hash noResults=noResults}} />
      </template>
    );
    await fillIn("[role='combobox']", "zzzz");

    assert.dom(".d-select__empty").hasText("Nothing like zzzz");
  });

  test("mid-composition input does not open or filter (IME)", async function (assert) {
    await render(<template><Host /></template>);
    const input = document.querySelector("[role='combobox']");

    input.value = "ban";
    input.dispatchEvent(new InputEvent("input", { isComposing: true }));
    await settled();
    assert
      .dom("[role='listbox']")
      .doesNotExist("a half-composed query neither opens nor filters");

    input.dispatchEvent(new CompositionEvent("compositionend"));
    await settled();
    assert
      .dom("[role='option']")
      .exists({ count: 1 }, "committing the composition filters");
    assert.dom("[role='option']").hasText("Banana");
  });

  test("a chosen typeahead value hides the input placeholder", async function (assert) {
    await render(
      <template>
        <DSelect
          @identifier="test-select"
          @options={{ITEMS}}
          @texts={{hash placeholder="Choose an option"}}
          @value={{1}}
        >
          <:selection as |option|>
            {{~option.record.name~}}
          </:selection>
          <:option as |option|>
            {{~option.record.name~}}
          </:option>
        </DSelect>
      </template>
    );

    assert
      .dom(".d-select__presentation")
      .hasText("Apple", "the selection presentation shows the chosen value");
    assert.strictEqual(
      find("[role='combobox']").placeholder,
      "",
      "the input shows no placeholder next to an already-chosen value"
    );
  });
});
module(
  "Integration | ui-kit | select | DSelect | typeahead, mobile",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      forceMobile();
    });

    test("contentClass: the caller's class reaches the mobile modal", async function (assert) {
      await render(
        <template>
          <DSelect @contentClass="fruit-stand" @options={{ITEMS}} />
        </template>
      );
      await click(".d-select__trigger");

      assert.dom(".fk-d-menu-modal").hasClass("fruit-stand");
    });

    test("tapping the trigger opens a modal that hosts the focused query input", async function (assert) {
      await render(<template><Host /></template>);

      assert
        .dom(".d-select__trigger [role='combobox']")
        .doesNotExist("no query input in the closed mobile trigger");

      await click(".d-select__trigger");

      assert
        .dom(".fk-d-menu-modal .d-select__filter")
        .exists("the query input renders inside the modal");
      assert.strictEqual(
        document.activeElement,
        find(".fk-d-menu-modal .d-select__filter"),
        "the modal input is focused on open"
      );

      await fillIn(".fk-d-menu-modal .d-select__filter", "ban");
      assert.dom("[role='option']").exists({ count: 1 });
      assert.dom("[role='option']").hasText("Banana");
    });

    test("the closed trigger uses the default selection label", async function (assert) {
      await render(<template><DefaultHost @value={{2}} /></template>);

      assert
        .dom(".d-select__presentation")
        .hasText("Banana", "mobile has the same block-free fallback");
    });

    test("the closed trigger starts the held value after its leading icon", async function (assert) {
      await render(
        <template>
          <div style="width: 400px">
            <DSelect
              @icon="globe"
              @options={{ITEMS}}
              @value={{2}}
              @variant="typeahead"
            />
          </div>
        </template>
      );

      const icon = find(".d-select__trigger .d-select__leading-icon");
      const value = find(".d-select__trigger .d-select__presentation");
      const caret = find(".d-select__trigger .d-select__caret");
      const gap = (from, to) =>
        to.getBoundingClientRect().left - from.getBoundingClientRect().right;

      assert.true(
        gap(icon, value) < 10,
        `the value sits beside the icon, not centered (${gap(icon, value)}px)`
      );
      assert.true(
        gap(value, caret) < 10,
        `the value fills the room up to the caret (${gap(value, caret)}px)`
      );
    });

    test("the closed root is a focusable button naming the field and its value", async function (assert) {
      await render(
        <template>
          <DSelect
            class="kt"
            @options={{ITEMS}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{2}}
          />
        </template>
      );

      assert
        .dom(".kt")
        .hasAttribute("role", "button")
        .doesNotHaveAria(
          "haspopup",
          "it names no pop-up type, so its expanded state is reported"
        )
        .hasAria("expanded", "false")
        .hasAria("label", "Fruit, Banana")
        .hasAttribute("tabindex", "0", "it is a tab stop");

      await focus(".kt");
      assert.dom(".kt").isFocused("it takes keyboard focus");
    });

    test("Enter, Space, ArrowDown and ArrowUp open the modal with focus in its query input", async function (assert) {
      for (const [key, name] of [
        ["Enter", "Enter"],
        [" ", "Space"],
        ["ArrowDown", "ArrowDown"],
        ["ArrowUp", "ArrowUp"],
      ]) {
        await render(
          <template><DSelect class="kt" @options={{ITEMS}} /></template>
        );

        await focus(".kt");
        await triggerKeyEvent(".kt", "keydown", key);

        assert.dom(".fk-d-menu-modal").exists(`${name}: the modal opens`);
        assert
          .dom(".fk-d-menu-modal .d-select__filter")
          .isFocused(`${name}: focus lands in the modal's query input`);
        await dSelect(".kt").close();
      }
    });

    test("Escape closes the modal and returns focus to the root", async function (assert) {
      await render(
        <template><DSelect class="kt" @options={{ITEMS}} /></template>
      );

      await focus(".kt");
      await triggerKeyEvent(".kt", "keydown", "Enter");
      await triggerKeyEvent(
        ".fk-d-menu-modal .d-select__filter",
        "keydown",
        "Escape"
      );

      assert.dom(".fk-d-menu-modal").doesNotExist("the modal closes");
      assert.dom(".kt").isFocused("focus returns to the trigger");
    });

    test("a disabled root is announced unavailable and stays shut", async function (assert) {
      await render(
        <template>
          <DSelect
            class="kt"
            @disabled={{true}}
            @options={{ITEMS}}
            @value={{2}}
          />
        </template>
      );

      assert
        .dom(".kt")
        .hasAttribute("role", "button")
        .hasAria("disabled", "true")
        .doesNotHaveAttribute("tabindex", "disabled leaves the tab order");

      await triggerKeyEvent(".kt", "keydown", "Enter");
      assert.dom(".fk-d-menu-modal").doesNotExist("Enter opens nothing");
    });

    test("the field's id, description and invalid state land on the root", async function (assert) {
      await render(
        <template>
          <DSelect
            class="kt"
            @describedBy="fruit-help"
            @id="fruit-field"
            @invalid={{true}}
            @options={{ITEMS}}
          />
        </template>
      );

      assert
        .dom("#fruit-field")
        .exists({ count: 1 }, "one element owns the id");
      assert
        .dom(".kt")
        .hasAttribute("id", "fruit-field")
        .hasAria("invalid", "true");
      assert.true(
        find(".kt")
          .getAttribute("aria-describedby")
          ?.split(" ")
          .includes("fruit-help"),
        "the field description describes the root"
      );
    });

    test("a multi root is a focusable button with display-only chips", async function (assert) {
      await render(
        <template>
          <DefaultHost @multiple={{true}} @value={{array 1 2}} />
        </template>
      );

      assert
        .dom(".d-select")
        .hasAttribute("role", "button")
        .hasAttribute("tabindex", "0");
      assert
        .dom(".d-select__trigger button.d-select__chip-remove")
        .doesNotExist("no remove buttons are nested in the button root");

      await focus(".d-select");
      await triggerKeyEvent(".d-select", "keydown", "Enter");
      assert.dom(".fk-d-menu-modal").exists("Enter on the root opens");
    });

    test("icon-only and control styling stay off a mobile typeahead", async function (assert) {
      await render(
        <template>
          <DSelect
            class="kt"
            @icon="gear"
            @iconOnly={{true}}
            @options={{ITEMS}}
            @texts={{hash ariaLabel="Settings"}}
            @value={{2}}
          />
        </template>
      );

      assert.dom(".kt").doesNotHaveClass("--icon-only");
      assert.dom(".kt").doesNotHaveClass("--control");
    });

    test("aria-controls references the listbox only while open", async function (assert) {
      await render(<template><DSelect @options={{ITEMS}} /></template>);

      assert
        .dom(".d-select")
        .doesNotHaveAttribute(
          "aria-controls",
          "a closed root has no reference"
        );

      await focus(".d-select");
      await triggerKeyEvent(".d-select", "keydown", "Enter");

      assert
        .dom(".d-select")
        .hasAttribute(
          "aria-controls",
          find(".fk-d-menu-modal [role='listbox']").id,
          "the open root references its rendered listbox"
        );

      await triggerKeyEvent(
        ".fk-d-menu-modal .d-select__filter",
        "keydown",
        "Escape"
      );

      assert
        .dom(".d-select")
        .doesNotHaveAttribute("aria-controls", "closing removes the reference");
    });

    test("Backspace and Delete clear the closed single and multi root without a clear button", async function (assert) {
      for (const multiple of [false, true]) {
        for (const key of ["Backspace", "Delete"]) {
          const name = `${key}, ${multiple ? "multi" : "single"}`;
          const value = tracked(multiple ? [1, 2] : 2);
          const onChange = (next) => (value.value = next);

          await render(
            <template>
              <DSelect
                @clearMode="keyboard"
                @multiple={{multiple}}
                @onChange={{onChange}}
                @options={{ITEMS}}
                @value={{value.value}}
              />
            </template>
          );

          assert
            .dom(".d-select__clear")
            .doesNotExist(
              `${name}: keyboard clearing is independent of the clear button`
            );

          await focus(".d-select");
          await triggerKeyEvent(".d-select", "keydown", key);

          assert.deepEqual(
            value.value,
            multiple ? [] : null,
            `${name}: the entire selection is cleared`
          );
          assert
            .dom(".d-select")
            .isFocused(`${name}: focus stays on the trigger`);
          assert
            .dom(".fk-d-menu-modal")
            .doesNotExist(`${name}: clearing does not open the modal`);
        }
      }
    });
  }
);
module(
  "Integration | ui-kit | select | DSelect | typeahead, desktop root",
  function (hooks) {
    setupRenderingTest(hooks);

    test("a desktop typeahead root stays a plain wrapper around its input", async function (assert) {
      await render(
        <template>
          <DSelect class="kt" @id="fruit-field" @options={{ITEMS}} />
        </template>
      );

      assert
        .dom(".kt")
        .doesNotHaveAttribute("role")
        .doesNotHaveAttribute("tabindex")
        .doesNotHaveAttribute("id");
      assert
        .dom(".kt [role='combobox']")
        .hasAttribute("id", "fruit-field", "the input keeps the field id");
    });
  }
);
module(
  "Integration | ui-kit | select | DSelect | input throttle",
  function (hooks) {
    setupRenderingTest(hooks);

    test("a query below @minChars shows a keep-typing hint and renders no list, skeleton, or source call", async function (assert) {
      let loadCalls = 0;
      const load = (filter) => {
        loadCalls++;
        return ITEMS.filter((item) =>
          item.name.toLowerCase().includes(filter.toLowerCase())
        );
      };

      await render(
        <template>
          <DSelect
            @identifier="test-select"
            @load={{load}}
            @minChars={{3}}
            @texts={{hash placeholder="Search"}}
          />
        </template>
      );

      await fillIn("[role='combobox']", "ap");

      assert
        .dom(".d-select__min-chars")
        .exists("a short query shows the keep-typing hint")
        .hasText(
          "Keep typing 1 more character…",
          "the hint counts the remaining characters"
        );
      assert
        .dom("[role='listbox']")
        .doesNotExist("no list renders below the threshold");
      assert
        .dom(".d-select__skeleton")
        .doesNotExist("no loading skeleton flashes below the threshold");
      assert.strictEqual(
        loadCalls,
        0,
        "the source is never called below the threshold"
      );
    });

    test("reaching @minChars, or any input with no @minChars (the default), renders the list and calls the source", async function (assert) {
      for (const [name, minChars, query] of [
        ["at @minChars", 3, "app"],
        ["no @minChars", undefined, "a"],
      ]) {
        let loadCalls = 0;
        const load = (filter) => {
          loadCalls++;
          return ITEMS.filter((item) =>
            item.name.toLowerCase().includes(filter.toLowerCase())
          );
        };

        await render(
          <template>
            <DSelect
              @identifier="test-select"
              @load={{load}}
              @minChars={{minChars}}
              @texts={{hash placeholder="Search"}}
            />
          </template>
        );

        await fillIn("[role='combobox']", query);
        await waitFor("[role='listbox']");

        assert
          .dom(".d-select__min-chars")
          .doesNotExist(`${name}: no keep-typing hint`);
        assert
          .dom("[role='listbox']")
          .exists(`${name}: the list renders once the query is long enough`);
        assert.true(loadCalls > 0, `${name}: the source is called`);
        await dSelect().close();
      }
    });

    test("dropping back below @minChars restores the keep-typing hint without asking the source", async function (assert) {
      const asked = [];
      const load = (filter) => {
        asked.push(filter);
        return ITEMS;
      };

      await render(
        <template>
          <DSelect
            @identifier="test-select"
            @load={{load}}
            @minChars={{3}}
            @texts={{hash placeholder="Search"}}
          />
        </template>
      );

      await fillIn("[role='combobox']", "app");
      await waitFor("[role='listbox']");
      assert.dom("[role='listbox']").exists("a long enough query lists");

      await fillIn("[role='combobox']", "ap");
      assert
        .dom("[role='listbox']")
        .doesNotExist("shrinking below the threshold hides the list");
      assert
        .dom(".d-select__min-chars")
        .exists("and restores the keep-typing hint");
      assert.deepEqual(
        asked,
        ["app"],
        "the source is never asked for the short query"
      );
    });

    for (const value of [1, 2.5]) {
      test(`@minChars of ${value} asserts: it must be a whole number of 2 or more`, async function (assert) {
        const messages = [];
        setupOnerror((error) => messages.push(error.message));
        const minChars = tracked(2);

        await render(
          <template>
            <DSelect @minChars={{minChars.value}} @options={{ITEMS}} />
          </template>
        );
        await click("[role='combobox']");

        assert.deepEqual(messages, [], "a minimum of 2 is accepted");

        minChars.value = value;
        await settled();

        assert.true(
          messages.some((message) => message.includes("@minChars")),
          `a minimum of ${value} asserts: ${messages}`
        );
      });
    }

    test("@minChars of 0 asserts too: leaving it out means no minimum", async function (assert) {
      const messages = [];
      setupOnerror((error) => messages.push(error.message));

      await render(
        <template><DSelect @minChars={{0}} @options={{ITEMS}} /></template>
      );
      await click("[role='combobox']");

      assert.true(
        messages.some((message) => message.includes("@minChars")),
        `the assertion names @minChars: ${messages}`
      );
    });

    test("@minChars on a static select asserts: it has no search field", async function (assert) {
      const messages = [];
      setupOnerror((error) => messages.push(error.message));

      await render(
        <template>
          <DSelect @minChars={{2}} @options={{ITEMS}} @variant="static" />
        </template>
      );

      assert.true(
        messages.some((message) => message.includes("@minChars")),
        `the assertion names @minChars: ${messages}`
      );
    });

    test("a client source renders instantly with no skeleton (debounce defaults off)", async function (assert) {
      await render(
        <template>
          <DSelect
            @identifier="test-select"
            @options={{ITEMS}}
            @variant="button"
          />
        </template>
      );

      await click(".d-select__trigger");

      assert
        .dom("[role='listbox']")
        .exists("the client list renders immediately");
      assert
        .dom(".d-select__skeleton")
        .doesNotExist("a synchronous source flashes no loading skeleton");
    });

    test("an empty query is below @minChars: the hint shows and the source is not called", async function (assert) {
      const filters = [];
      const load = (filter) => {
        filters.push(filter);
        return ITEMS;
      };

      await render(
        <template>
          <DSelect @identifier="test-select" @load={{load}} @minChars={{3}} />
        </template>
      );

      await click("[role='combobox']");

      assert
        .dom(".d-select__min-chars")
        .exists(
          "an empty query is below the minimum, so the hint shows on open"
        )
        .hasText(
          "Keep typing 3 more characters…",
          "the hint counts from the full minimum"
        );
      assert
        .dom("[role='listbox']")
        .doesNotExist("no list flashes on open below the minimum");
      assert.strictEqual(
        filters.length,
        0,
        "the source is not called for a below-minimum empty query"
      );
    });

    test("@debounce={{false}} never enters a loading state", async function (assert) {
      const filters = [];
      const load = (filter) => {
        filters.push(filter);
        return ITEMS.filter((item) =>
          item.name.toLowerCase().includes(filter.toLowerCase())
        );
      };

      await render(
        <template>
          <DSelect
            @debounce={{false}}
            @identifier="test-select"
            @load={{load}}
            @variant="button"
          />
        </template>
      );

      await click(".d-select__trigger");
      await fillIn(".d-select__filter", "ban");

      assert
        .dom(".d-select__skeleton")
        .doesNotExist("an explicit false never enters a loading state");
      assert
        .dom("[role='option']")
        .exists({ count: 1 }, "the re-filtered result renders")
        .hasText("Banana", "the latest synchronous result is shown");
      assert.strictEqual(
        filters.at(-1),
        "ban",
        "false is preserved instead of falling back to the async-source default"
      );
    });

    test("a create-enabled select offers no create row below @minChars, and a create row when the source has no matches", async function (assert) {
      await render(
        <template>
          <DSelect
            @allowCreate={{true}}
            @createOption={{createTyped}}
            @identifier="test-select"
            @minChars={{3}}
            @options={{ITEMS}}
          />
        </template>
      );

      await fillIn("[role='combobox']", "xy");

      assert
        .dom("[role='option'].--create")
        .doesNotExist("the synthetic create item is not built below threshold");
      assert
        .dom(".d-select__min-chars")
        .hasText(
          "Keep typing 1 more character…",
          "the threshold hint replaces all list items"
        );

      await render(
        <template>
          <DSelect
            @allowCreate={{true}}
            @createOption={{createTyped}}
            @identifier="test-select"
            @options={{ITEMS}}
          />
        </template>
      );

      await fillIn("[role='combobox']", "dragonfruit");

      assert
        .dom("[role='option'].--create")
        .exists("the synthetic create row replaces the raw empty state")
        .hasText("Add “dragonfruit”", "the row names the proposed value");
      assert
        .dom(".d-select__empty")
        .doesNotExist("the final list is not treated as empty");
    });

    test("mobile typeahead renders the @minChars hint inside its modal", async function (assert) {
      forceMobile();

      await render(
        <template>
          <DSelect
            @identifier="test-select"
            @minChars={{3}}
            @options={{ITEMS}}
          />
        </template>
      );

      await click(".d-select__trigger");
      await fillIn(".fk-d-menu-modal .d-select__filter", "ap");

      assert
        .dom(".fk-d-menu-modal .d-select__min-chars")
        .hasText(
          "Keep typing 1 more character…",
          "the mobile modal contains the visible status hint"
        );
      assert
        .dom(".fk-d-menu-modal [role='listbox']")
        .doesNotExist("the modal list is gated below threshold");
    });

    test("the same remaining @minChars count is not announced twice, but re-entering below it announces again", async function (assert) {
      const announce = spyAnnounce(this);

      await render(
        <template>
          <DSelect
            @identifier="test-select"
            @minChars={{3}}
            @options={{ITEMS}}
          />
        </template>
      );

      await fillIn("[role='combobox']", "a");
      await fillIn("[role='combobox']", "b");

      assert.strictEqual(
        announce.withArgs("Keep typing 2 more characters…", "polite").callCount,
        1,
        "changing the query without changing the remaining count stays silent"
      );

      announce.resetHistory();
      await render(
        <template>
          <DSelect
            @identifier="test-select"
            @minChars={{3}}
            @options={{ITEMS}}
          />
        </template>
      );

      await fillIn("[role='combobox']", "a");
      await fillIn("[role='combobox']", "app");
      await fillIn("[role='combobox']", "a");

      assert.strictEqual(
        announce.withArgs("Keep typing 2 more characters…", "polite").callCount,
        2,
        "leaving and re-entering the below-threshold state re-announces the hint"
      );
    });

    test("below @minChars the typeahead combobox and the button panel filter advertise no listbox reference", async function (assert) {
      for (const [variant, input, open] of [
        // Typing into the typeahead opens it; the button needs its panel opened first.
        ["typeahead", "[role='combobox']", () => {}],
        ["button", ".d-select__filter", () => click(".d-select__trigger")],
      ]) {
        await render(
          <template>
            <DSelect
              @identifier="test-select"
              @minChars={{3}}
              @options={{ITEMS}}
              @variant={{variant}}
            />
          </template>
        );

        await open();
        await fillIn(input, "ap");

        assert
          .dom(".d-select__min-chars")
          .exists(`${variant}: the keep-typing hint is shown below threshold`);
        assert
          .dom(input)
          .doesNotHaveAttribute(
            "aria-controls",
            `${variant}: no dangling aria-controls while no listbox is rendered`
          )
          .doesNotHaveAttribute(
            "aria-owns",
            `${variant}: no dangling aria-owns while no listbox is rendered`
          );
        await dSelect().close();
      }
    });

    test("@debounce on a client source asserts: only a server source waits", async function (assert) {
      const messages = [];
      setupOnerror((error) => messages.push(error.message));

      await render(
        <template>
          <DSelect
            @debounce={{true}}
            @identifier="test-select"
            @options={{ITEMS}}
            @variant="button"
          />
        </template>
      );

      assert.true(
        messages.some((message) => message.includes("@debounce")),
        `the assertion names @debounce: ${messages}`
      );
    });

    // A screen reader's typing echo cuts off anything spoken while the user is still typing, and
    // the next keystroke changes the count anyway. The hint waits for typing to settle, like the
    // result count, and reads what is current then.
    module("keep-typing hint while typing", function (nestedHooks) {
      let announce;

      nestedHooks.beforeEach(function () {
        announce = spyAnnounce(this);
      });

      const hints = () =>
        announce
          .getCalls()
          .map((call) => call.args[0])
          .filter((message) => message.startsWith("Keep typing"));

      test("is spoken once typing settles, with the count it settled on", async function (assert) {
        await render(
          <template><DSelect @minChars={{4}} @options={{ITEMS}} /></template>
        );

        // Don't settle the first search: its hint must still be waiting when typing goes on.
        await dSelect().search("a", { settle: false });
        await dSelect().search("ab");

        assert.deepEqual(hints(), ["Keep typing 2 more characters…"]);
      });

      test("is never spoken once the query reaches the minimum or the panel closes before it settles", async function (assert) {
        await render(
          <template><DSelect @minChars={{3}} @options={{ITEMS}} /></template>
        );

        // Don't settle the first search: its hint must still be waiting when typing goes on.
        await dSelect().search("a", { settle: false });
        await dSelect().search("app");

        assert.deepEqual(hints(), [], "the query reached the minimum");

        await render(
          <template><DSelect @minChars={{3}} @options={{ITEMS}} /></template>
        );

        // Don't settle: the panel must close while the hint is still waiting to be spoken.
        await dSelect().search("a", { settle: false });
        assert.dom(".d-select__min-chars").exists("the hint is showing");
        // A close removes the panel only after a paint. Holding the frames keeps it on the page
        // until the paint wait gives up, well past the hint's delay.
        const sandbox = sinon.createSandbox();
        sandbox.stub(document, "hidden").value(false);
        sandbox.stub(window, "requestAnimationFrame");
        try {
          await dSelect(".d-select").close();
        } finally {
          sandbox.restore();
        }

        assert.dom(".d-select__min-chars").doesNotExist("the panel closed");
        assert.deepEqual(hints(), []);
      });

      test("is not a live region, so its changing text is spoken only by the announcement", async function (assert) {
        await render(
          <template><DSelect @minChars={{3}} @options={{ITEMS}} /></template>
        );

        await fillIn("[role='combobox']", "a");

        assert
          .dom(".d-select__min-chars")
          .doesNotHaveAttribute("role")
          .doesNotHaveAttribute("aria-live");
        assert.strictEqual(
          find(".d-select__min-chars").closest(
            "[aria-live], [role='status'], [role='alert'], [role='log']"
          ),
          null,
          "nor inside one"
        );
      });
    });
  }
);
module(
  "Integration | ui-kit | select | DSelect | re-selection",
  function (hooks) {
    setupRenderingTest(hooks);

    // The cursor opens on the selection, so an inert Enter there would read as a broken control.
    test("Enter or a click on the restored selection closes without emitting a change", async function (assert) {
      for (const [name, pick] of [
        [
          "Enter",
          () => triggerKeyEvent("[role='combobox']", "keydown", "Enter"),
        ],
        ["click", () => click("[role='option'].--active")],
      ]) {
        let changes = 0;
        const onChange = () => changes++;

        await render(
          <template>
            <DSelect @onChange={{onChange}} @options={{ITEMS}} @value={{2}} />
          </template>
        );

        await click("[role='combobox']");
        assert
          .dom("[role='option'].--active")
          .hasText("Banana", `${name}: the cursor is on the selection`);

        await pick();

        assert
          .dom("[role='listbox']")
          .doesNotExist(`${name}: the overlay closes`);
        assert.strictEqual(
          changes,
          0,
          `${name}: re-picking the same value emits nothing`
        );
      }
    });

    test("selecting the current value while closed does not steal focus", async function (assert) {
      // A consumer may call select() after a request, once the user has moved on.
      let control;
      const items = [
        selectOption(
          { id: "act", name: "Act now" },
          { onSelect: (_record, handle) => (control = handle) }
        ),
        ...ITEMS,
      ];

      await render(
        <template>
          <input class="elsewhere" />
          <DSelect @options={{items}} @value={{2}} />
        </template>
      );

      await click("[role='combobox']");
      await click("[role='option']");
      await triggerKeyEvent("[role='combobox']", "keydown", "Escape");
      assert.dom("[role='listbox']").doesNotExist("the overlay is closed");

      await focus(".elsewhere");
      control.select(ITEMS[1]);
      await settled();

      assert.dom(".elsewhere").isFocused("focus stays where the user put it");
    });
  }
);
module("Integration | ui-kit | select | DSelect | refilter", function (hooks) {
  setupRenderingTest(hooks);

  // A large paged set with a declared total, so the windowed list and page accumulator both run.
  const ALL = Array.from({ length: 5000 }, (_, i) => ({
    id: i + 1,
    name: `Option ${i + 1}`,
  }));

  function pagedLoad(queries) {
    return (filter, { offset = 0, limit = 50 } = {}) => {
      queries.push(filter);
      const matched = filter
        ? ALL.filter((item) => item.name.includes(filter))
        : ALL;
      return Promise.resolve({
        options: matched.slice(offset, offset + limit),
        total: matched.length,
      });
    };
  }

  test("re-queries a paginated source when the query is shortened", async function (assert) {
    const queries = [];
    const load = pagedLoad(queries);

    await render(<template><DSelect @load={{load}} /></template>);

    await fillIn("[role='combobox']", "123");

    const longQueryRows = findAll("[role='option']").length;
    assert.true(longQueryRows > 0, "the longer query renders its matches");

    // A real deletion: `fillIn` skips the keydown, where DSelect handles Backspace.
    const input = find("[role='combobox']");
    await triggerKeyEvent(input, "keydown", "Backspace");
    input.value = "12";
    await triggerEvent(input, "input");

    assert.deepEqual(
      queries,
      ["123", "12"],
      "shortening the query issues a new request"
    );
    // "12" matches strictly more rows than "123".
    assert.true(
      findAll("[role='option']").length > longQueryRows,
      "the list re-renders for the shortened query rather than keeping the old rows"
    );
  });
});
/** A create record whose id and name are the typed text. */
const createTyped = (filter) => ({ id: filter, name: filter });
