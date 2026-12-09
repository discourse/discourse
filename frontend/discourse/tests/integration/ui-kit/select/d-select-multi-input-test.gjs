import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import {
  click,
  fillIn,
  find,
  findAll,
  render,
  settled,
  triggerKeyEvent,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import A11yLiveRegions from "discourse/components/a11y/live-regions";
import { disableClearA11yAnnouncementsInTests } from "discourse/services/a11y";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import DSelect from "discourse/ui-kit/select/d-select";

// A multi-select renders chips inline with a typeahead input. These tests assert observable
// behaviour, since the failures they guard against are silent.

const ITEMS = [
  { id: 1, name: "Apple" },
  { id: 2, name: "Banana" },
  { id: 3, name: "Cherry pie" },
];

/** A controlled host that owns `@value` and updates it from `@onChange`, as a consumer does. */
class MultiHost extends Component {
  @tracked value = this.args.value ?? [];

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @identifier="multi-flip"
      @multiple={{true}}
      @onChange={{this.onChange}}
      @options={{ITEMS}}
      @texts={{hash placeholder="Add some"}}
      @value={{this.value}}
    >
      <:selection as |option|>
        {{~option.record.name~}}
      </:selection>
      <:option as |option|>
        {{~option.record.name~}}
      </:option>
    </DSelect>
  </template>
}

const TRIGGER_INPUT = ".d-select__trigger [role='combobox']";

/** Renders an empty MultiHost beside the live regions. */
function renderWithLiveRegions() {
  return render(
    <template>
      <MultiHost />
      <A11yLiveRegions />
    </template>
  );
}

module(
  "Integration | ui-kit | select | DSelect | multi input",
  function (hooks) {
    setupRenderingTest(hooks);

    test("the multi trigger is an inline combobox present before opening, and typing in it filters the list and drives the highlight", async function (assert) {
      await render(<template><MultiHost /></template>);

      assert
        .dom(TRIGGER_INPUT)
        .exists("the multi trigger hosts an inline combobox input")
        .hasAttribute("aria-autocomplete", "list");
      assert.dom("[role='listbox']").doesNotExist("closed on render");

      await fillIn(TRIGGER_INPUT, "ban");

      assert.dom("[role='listbox']").exists("typing opens the list");
      assert.dom("[role='option']").exists({ count: 1 }).hasText("Banana");

      const active = find("[role='option'].--active");
      assert.dom(active).hasText("Banana", "the match is highlighted");
      assert
        .dom(TRIGGER_INPUT)
        .hasAttribute(
          "aria-activedescendant",
          active.id,
          "aria-activedescendant points at the highlighted option"
        );
    });

    test("auto-highlights the first match; Enter adds it without an ArrowDown", async function (assert) {
      await render(<template><MultiHost /></template>);

      assert.dom(TRIGGER_INPUT).exists("inline input is present");
      await fillIn(TRIGGER_INPUT, "app");
      await triggerKeyEvent(TRIGGER_INPUT, "keydown", "Enter");

      assert
        .dom(".d-select__chip")
        .exists({ count: 1 }, "the highlighted match becomes a chip");
      // The chip also holds the remove button's screen-reader text.
      assert.dom(".d-select__chip-label").hasText("Apple");
      assert.dom("[role='listbox']").exists("multi stays open after a pick");
    });

    test("selecting adds a chip, keeps the menu open, clears the query, keeps input focus, flags the row", async function (assert) {
      await render(<template><MultiHost /></template>);

      assert.dom(TRIGGER_INPUT).exists("inline input is present");
      await fillIn(TRIGGER_INPUT, "ban");
      await click("[role='option']");

      assert.dom(".d-select__chip").exists({ count: 1 }, "a chip is added");
      assert.dom(".d-select__chip-label").hasText("Banana");
      assert.dom("[role='listbox']").exists("the menu stays open");
      assert
        .dom("[role='listbox']")
        .hasAttribute(
          "aria-multiselectable",
          "true",
          "the listbox declares multi-select semantics"
        );
      assert
        .dom(TRIGGER_INPUT)
        .hasValue("", "the query is reset after the add");
      assert.strictEqual(
        document.activeElement,
        find(TRIGGER_INPUT),
        "focus stays in the query input across the add"
      );
      assert
        .dom("[role='option'][aria-selected='true']")
        .hasText(
          "Banana",
          "the picked row stays in the list, flagged selected"
        );
    });

    test("the query resets only on ADD — removing a chip mid-query keeps the typed text", async function (assert) {
      await render(<template><MultiHost @value={{array 1 2}} /></template>);

      assert.dom(TRIGGER_INPUT).exists("inline input is present");
      await fillIn(TRIGGER_INPUT, "cher");
      await click(".d-select__chip .d-select__chip-remove");

      assert
        .dom(TRIGGER_INPUT)
        .hasValue("cher", "removing a chip does not wipe the typed query");
      assert.dom(".d-select__chip").exists({ count: 1 }, "one chip removed");
    });

    test("Backspace on the empty input removes the last chip; not with text; not mid-composition", async function (assert) {
      await render(<template><MultiHost @value={{array 1 2}} /></template>);

      const input = find(TRIGGER_INPUT);
      assert.dom(input).exists("inline input is present");
      assert.dom(".d-select__chip").exists({ count: 2 });

      input.focus();
      await triggerKeyEvent(input, "keydown", "Backspace");
      assert
        .dom(".d-select__chip")
        .exists(
          { count: 1 },
          "Backspace on the empty input removes the last chip"
        );

      await fillIn(input, "x");
      await triggerKeyEvent(input, "keydown", "Backspace");
      assert
        .dom(".d-select__chip")
        .exists(
          { count: 1 },
          "Backspace with text in the input does not remove a chip"
        );

      await fillIn(input, "");
      input.dispatchEvent(
        new KeyboardEvent("keydown", {
          key: "Backspace",
          isComposing: true,
          bubbles: true,
          cancelable: true,
        })
      );
      await settled();
      assert
        .dom(".d-select__chip")
        .exists({ count: 1 }, "a composing Backspace does not remove a chip");
    });

    test("removing a chip via its × keeps the menu open and does not crash", async function (assert) {
      await render(<template><MultiHost @value={{array 1 2}} /></template>);

      assert.dom(TRIGGER_INPUT).exists("inline input is present");
      await fillIn(TRIGGER_INPUT, "");
      await triggerKeyEvent(TRIGGER_INPUT, "keydown", "ArrowDown");
      assert.dom("[role='listbox']").exists("the menu is open");

      await click(".d-select__chip .d-select__chip-remove");
      assert
        .dom("[role='listbox']")
        .exists("removing a chip keeps the menu open");
      assert.dom(".d-select__chip").exists({ count: 1 }, "one chip removed");
    });

    test("adding announces 'Added <label>' politely with no trailing result count", async function (assert) {
      disableClearA11yAnnouncementsInTests();

      await renderWithLiveRegions();

      assert.dom(TRIGGER_INPUT).exists("inline input is present");
      await fillIn(TRIGGER_INPUT, "ban");
      await click("[role='option']");

      assert
        .dom("#a11y-announcements-polite")
        .hasText(
          "Added Banana",
          "the add is announced without a trailing result count"
        );
    });

    test("a query made after an add still reports its outcome", async function (assert) {
      disableClearA11yAnnouncementsInTests();

      await renderWithLiveRegions();

      assert.dom(TRIGGER_INPUT).exists("inline input is present");
      await triggerKeyEvent(TRIGGER_INPUT, "keydown", "ArrowDown");
      await click("[role='option']");

      // Only an empty result announces unconditionally; a match would speak through its row.
      await fillIn(TRIGGER_INPUT, "zzzz");

      assert
        .dom("#a11y-announcements-polite")
        .includesText(
          "No results",
          "a genuine post-add filter still reports its outcome"
        );
    });

    test("a suppressed count still records last-known, so a later genuine search is announced", async function (assert) {
      disableClearA11yAnnouncementsInTests();

      await renderWithLiveRegions();

      assert.dom(TRIGGER_INPUT).exists("inline input is present");
      await fillIn(TRIGGER_INPUT, "ban");

      await click("[role='option']");

      // Unless the suppressed count was recorded, this would read as a repeat and be swallowed.
      await fillIn(TRIGGER_INPUT, "ban");

      assert
        .dom("#a11y-announcements-polite")
        .includesText(
          "result",
          "the repeated genuine search re-announces its count (suppress did not go stale)"
        );
    });

    const REMOVE = ".d-select__chip-remove";

    test("ArrowLeft enters the chip group at the last chip; arrows move within it and past the last back to the input", async function (assert) {
      await render(<template><MultiHost @value={{array 1 2}} /></template>);

      const input = find(TRIGGER_INPUT);
      input.focus();
      await triggerKeyEvent(input, "keydown", "ArrowLeft");

      const buttons = findAll(REMOVE);
      assert.strictEqual(
        document.activeElement,
        buttons[buttons.length - 1],
        "focus enters at the chip nearest the input (the last one)"
      );
      buttons.forEach((button) =>
        assert
          .dom(button)
          .hasAttribute(
            "tabindex",
            "-1",
            "every chip remove button is out of the tab order — the input is the sole tab stop"
          )
      );

      await triggerKeyEvent(buttons[1], "keydown", "ArrowLeft");
      assert.strictEqual(
        document.activeElement,
        buttons[0],
        "ArrowLeft moves to the previous chip"
      );

      await triggerKeyEvent(buttons[0], "keydown", "ArrowLeft");
      assert.strictEqual(
        document.activeElement,
        buttons[0],
        "ArrowLeft at the left edge does not leave the group"
      );

      await triggerKeyEvent(buttons[0], "keydown", "ArrowRight");
      assert.strictEqual(
        document.activeElement,
        buttons[1],
        "ArrowRight moves to the next chip"
      );

      await triggerKeyEvent(buttons[1], "keydown", "ArrowRight");
      assert.strictEqual(
        document.activeElement,
        input,
        "ArrowRight off the input-side edge returns focus to the query input"
      );
    });

    test("Backspace or Delete on a focused chip removes it and moves focus to the previous chip", async function (assert) {
      for (const key of ["Backspace", "Delete"]) {
        await render(<template><MultiHost @value={{array 1 2 3}} /></template>);

        const input = find(TRIGGER_INPUT);
        input.focus();
        await triggerKeyEvent(input, "keydown", "ArrowLeft");
        await triggerKeyEvent(findAll(REMOVE)[2], "keydown", "ArrowLeft");
        // The accessible name leads with the item label, then the removal hint.
        const labelledby = document.activeElement
          .getAttribute("aria-labelledby")
          .split(" ");
        assert.true(
          labelledby[0].endsWith("-label"),
          `${key}: the chip announces the item before the removal hint`
        );

        await triggerKeyEvent(findAll(REMOVE)[1], "keydown", key);

        assert
          .dom(".d-select__chip")
          .exists({ count: 2 }, `${key}: the focused chip is removed`);
        assert.dom(".d-select__chip-label").exists({ count: 2 });
        const buttons = findAll(REMOVE);
        assert.strictEqual(
          document.activeElement,
          buttons[0],
          `${key}: focus moves to the previous chip (Apple)`
        );
      }
    });

    test("removing the only chip via the keyboard returns focus to the input", async function (assert) {
      await render(<template><MultiHost @value={{array 1}} /></template>);

      const input = find(TRIGGER_INPUT);
      input.focus();
      await triggerKeyEvent(input, "keydown", "ArrowLeft");
      await triggerKeyEvent(findAll(REMOVE)[0], "keydown", "Backspace");

      assert.dom(".d-select__chip").doesNotExist("the last chip is removed");
      assert.strictEqual(
        document.activeElement,
        find(TRIGGER_INPUT),
        "focus falls back to the query input when no chip remains"
      );
    });

    test("Escape while a chip is focused closes the menu, leaving focus on the chip", async function (assert) {
      await render(<template><MultiHost @value={{array 1 2}} /></template>);

      const input = find(TRIGGER_INPUT);
      input.focus();
      await triggerKeyEvent(input, "keydown", "ArrowDown");
      assert.dom("[role='listbox']").exists("the menu is open");
      await triggerKeyEvent(input, "keydown", "ArrowLeft");
      assert
        .dom(document.activeElement)
        .hasClass("d-select__chip-remove", "focus entered the chips");

      await triggerKeyEvent(findAll(REMOVE)[1], "keydown", "Escape");

      assert.dom("[role='listbox']").doesNotExist("Escape closes the menu");
      assert
        .dom(document.activeElement)
        .hasClass(
          "d-select__chip-remove",
          "focus stays on the chip after the menu closes"
        );
    });

    test("ArrowDown from a focused chip moves focus to the input and opens the menu", async function (assert) {
      await render(<template><MultiHost @value={{array 1 2}} /></template>);

      const input = find(TRIGGER_INPUT);
      input.focus();
      await triggerKeyEvent(input, "keydown", "ArrowLeft");
      assert
        .dom(document.activeElement)
        .hasClass("d-select__chip-remove", "focus is on a chip");
      assert.dom("[role='listbox']").doesNotExist("the menu is closed");

      await triggerKeyEvent(findAll(REMOVE)[1], "keydown", "ArrowDown");

      assert.dom("[role='listbox']").exists("ArrowDown opens the menu");
      assert.strictEqual(
        document.activeElement,
        find(TRIGGER_INPUT),
        "focus moves to the query input"
      );
      assert
        .dom("[role='option'].--active")
        .exists("the first option is highlighted for aria-activedescendant");
    });

    test("the query input lists the chip-navigation hint among its descriptions", async function (assert) {
      await render(<template><MultiHost @value={{array 1}} /></template>);

      assert
        .dom(TRIGGER_INPUT)
        .hasAttribute(
          "aria-describedby",
          /.+/,
          "the input names a describedby target while chips exist"
        );
      const ids = find(TRIGGER_INPUT)
        .getAttribute("aria-describedby")
        .split(" ");
      assert.true(
        ids.every((id) => document.getElementById(id)),
        "every description it names exists"
      );
      assert.true(
        ids.some(
          (id) =>
            document.getElementById(id).textContent.trim() ===
            "Press Left arrow to reach selected items."
        ),
        "one of them tells keyboard users how to reach the chips"
      );
    });

    test("ArrowLeft with a non-empty query, with no selection, or mid-composition does not enter the chips", async function (assert) {
      await render(<template><MultiHost @value={{array 1}} /></template>);

      await fillIn(TRIGGER_INPUT, "x");
      await triggerKeyEvent(TRIGGER_INPUT, "keydown", "ArrowLeft");

      assert.strictEqual(
        document.activeElement,
        find(TRIGGER_INPUT),
        "ArrowLeft mid-query keeps the caret in the input"
      );

      await render(<template><MultiHost /></template>);
      let input = find(TRIGGER_INPUT);
      input.focus();
      await triggerKeyEvent(input, "keydown", "ArrowLeft");

      assert.dom(".d-select__chip").doesNotExist("no chips to enter");
      assert.strictEqual(
        document.activeElement,
        input,
        "ArrowLeft with an empty control does nothing"
      );

      await render(<template><MultiHost @value={{array 1 2}} /></template>);
      input = find(TRIGGER_INPUT);
      input.focus();
      // The internal handler does not shield a composing ArrowLeft, so the entry guard must.
      input.dispatchEvent(
        new KeyboardEvent("keydown", {
          key: "ArrowLeft",
          isComposing: true,
          bubbles: true,
          cancelable: true,
        })
      );
      await settled();

      assert.strictEqual(
        document.activeElement,
        input,
        "a composing ArrowLeft keeps focus in the input"
      );
    });

    test("ArrowLeft with a modifier stays with the browser", async function (assert) {
      for (const modifier of ["altKey", "metaKey", "shiftKey", "ctrlKey"]) {
        await render(<template><MultiHost @value={{array 1 2}} /></template>);

        const input = find(TRIGGER_INPUT);
        input.focus();
        const event = new KeyboardEvent("keydown", {
          key: "ArrowLeft",
          [modifier]: true,
          bubbles: true,
          cancelable: true,
        });
        input.dispatchEvent(event);
        await settled();

        assert.strictEqual(
          document.activeElement,
          input,
          `${modifier}: focus stays in the input`
        );
        assert.false(
          event.defaultPrevented,
          `${modifier}: the browser keeps the key, such as Alt+Left for Back`
        );
      }
    });
  }
);
