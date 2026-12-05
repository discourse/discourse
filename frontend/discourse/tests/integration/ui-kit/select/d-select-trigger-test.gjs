import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { getDebugFunction, setDebugFunction } from "@ember/debug";
import { array, hash } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { getOwner } from "@ember/owner";
import { trackedObject } from "@ember/reactive/collections";
import {
  click,
  fillIn,
  find,
  findAll,
  focus,
  getRootElement,
  render,
  resetOnerror,
  settled,
  setupOnerror,
  triggerKeyEvent,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import loadAccessibleName from "discourse/lib/load-accessible-name";
import { forceMobile } from "discourse/lib/mobile";
import { capabilities } from "discourse/services/capabilities";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import {
  Host,
  ITEMS,
  optionWithText,
} from "discourse/tests/helpers/d-select-hosts";
import DModal from "discourse/ui-kit/d-modal";
import DSelect from "discourse/ui-kit/select/d-select";
import { selectOption } from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";

const noop = () => {};

// A controlled host that forwards the trigger-frame args (icon / caret / clear / lock).
class FrameHost extends Component {
  @tracked value = this.args.value ?? (this.args.multiple ? [] : null);

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @caretIcon={{@caretIcon}}
      @clearMode={{@clearMode}}
      @disabled={{@disabled}}
      @icon={{@icon}}
      @identifier="test-select"
      @multiple={{@multiple}}
      @onChange={{this.onChange}}
      @options={{ITEMS}}
      @panelChips={{@panelChips}}
      @readonly={{@readonly}}
      @value={{this.value}}
      @variant={{@variant}}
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

/**
 * The text a screen reader reads from an element's contents, which for a static combobox is its
 * value: hidden subtrees are skipped.
 */
function readableTextOf(element) {
  const walker = document.createTreeWalker(element, NodeFilter.SHOW_TEXT, {
    acceptNode: (node) =>
      node.parentElement.closest("[aria-hidden='true']")
        ? NodeFilter.FILTER_REJECT
        : NodeFilter.FILTER_ACCEPT,
  });
  const parts = [];
  while (walker.nextNode()) {
    parts.push(walker.currentNode.textContent);
  }
  return parts.join(" ").replace(/\s+/g, " ").trim();
}

/**
 * The first remove button whose hit area, `distance` CSS pixels out from its center in each
 * direction, lies inside the field's visible box, so clipping by the field's scroll cannot
 * decide the result.
 */
function probeableButton(field, distance) {
  const box = field.getBoundingClientRect();
  const scale = box.height / field.offsetHeight || 1;
  const reach = distance * scale;
  return [...field.querySelectorAll(".d-select__chip-remove")].find(
    (button) => {
      const rect = button.getBoundingClientRect();
      const x = rect.left + rect.width / 2;
      const y = rect.top + rect.height / 2;
      return (
        x - reach > box.left &&
        x + reach < box.right &&
        y - reach > box.top &&
        y + reach < box.bottom
      );
    }
  );
}

/** Whether points `distance` CSS pixels above, below, left and right of the center hit `target`. */
function hitsAround(target, distance) {
  const rect = target.getBoundingClientRect();
  const scale = rect.height / target.offsetHeight || 1;
  const x = rect.left + rect.width / 2;
  const y = rect.top + rect.height / 2;
  const reach = distance * scale;
  return [
    [0, -reach],
    [0, reach],
    [-reach, 0],
    [reach, 0],
  ].every(([dx, dy]) => {
    const hit = document.elementFromPoint(x + dx, y + dy);
    return hit === target || target.contains(hit);
  });
}

/**
 * Records every distinct "query|pending|skeleton" state the header renders. Polling cannot see
 * the pending-only state, because test timers shorten the skeleton delay to a single tick.
 */
function recordHeaderFrames() {
  const frames = [];
  const record = () => {
    const parts = ["query", "pending", "skeleton"].map((key) =>
      find(`.test-${key}`)?.textContent.trim()
    );
    const frame = parts.join("|");
    if (parts.every((part) => part !== undefined) && frames.at(-1) !== frame) {
      frames.push(frame);
    }
  };
  const observer = new MutationObserver(record);
  observer.observe(getRootElement(), {
    characterData: true,
    childList: true,
    subtree: true,
  });
  return {
    stop() {
      observer.disconnect();
      return frames;
    },
  };
}

module(
  "Integration | ui-kit | select | DSelect (@selectedIcon)",
  function (hooks) {
    setupRenderingTest(hooks);

    test("a single-select renders @selectedIcon on the selected option", async function (assert) {
      await render(
        <template>
          <DSelect @options={{ITEMS}} @selectedIcon="star" @value={{1}} />
        </template>
      );
      await click("[role='combobox']");

      assert
        .dom(
          "[role='option'][aria-selected='true'] .d-select__option-selected-icon.d-icon-star"
        )
        .exists("the selected row carries the custom icon in single-select");
    });

    test("a single-select marks the held option with a check", async function (assert) {
      await render(
        <template><DSelect @options={{ITEMS}} @value={{1}} /></template>
      );
      await click("[role='combobox']");

      assert
        .dom(
          "[role='option'][aria-selected='true'] .d-select__option-selected-icon.d-icon-check"
        )
        .hasStyle({ visibility: "visible" }, "the held row shows the check");
      assert
        .dom(
          "[role='option'][aria-selected='false'] .d-select__option-selected-icon"
        )
        .hasStyle(
          { visibility: "hidden" },
          "the other rows only keep room for it"
        );
    });

    test("a single-select that holds nothing leaves no room for the check", async function (assert) {
      const value = tracked(null);

      await render(
        <template>
          <DSelect @options={{ITEMS}} @value={{value.value}} />
        </template>
      );
      await click("[role='combobox']");

      assert
        .dom("[role='option'] .d-select__option-selected-icon")
        .doesNotExist("there is nothing to mark");

      value.value = 1;
      await settled();

      assert
        .dom("[role='option'][aria-selected='true'] .d-icon-check")
        .exists("a value set while the list is open is marked");
    });

    test("a single-select marks the none option while it is what the select holds", async function (assert) {
      await render(
        <template><DSelect @noneOption={{true}} @options={{ITEMS}} /></template>
      );
      await click("[role='combobox']");

      assert
        .dom("[role='option'].--none .d-icon-check")
        .hasStyle({ visibility: "visible" });
    });

    test("@selectedIcon={{false}} leaves a single-select without a marker", async function (assert) {
      const icon = tracked(false);

      await render(
        <template>
          <DSelect
            @options={{ITEMS}}
            @selectedIcon={{icon.value}}
            @value={{1}}
          />
        </template>
      );
      await click("[role='combobox']");

      assert
        .dom("[role='option'] .d-select__option-selected-icon")
        .doesNotExist();

      icon.value = null;
      await settled();

      assert
        .dom("[role='option'][aria-selected='true'] .d-icon-check")
        .exists("only false turns it off, so a missing icon keeps the check");
    });

    test("@selectedIcon={{false}} asserts on a multi-select", async function (assert) {
      const messages = [];
      setupOnerror((error) => messages.push(error.message));

      await render(
        <template>
          <DSelect
            @multiple={{true}}
            @options={{ITEMS}}
            @selectedIcon={{false}}
          />
        </template>
      );
      await click("[role='combobox']");

      assert.true(
        messages.some((message) => message.includes("@selectedIcon")),
        `the assertion names @selectedIcon: ${messages}`
      );
    });
  }
);

module(
  "Integration | ui-kit | select | DSelect (@showCaret)",
  function (hooks) {
    setupRenderingTest(hooks);

    test("the caret shows by default", async function (assert) {
      await render(<template><DSelect @options={{ITEMS}} /></template>);

      assert
        .dom(".d-select__caret")
        .exists("the trigger shows a caret without @showCaret");
    });

    test("@showCaret={{false}} suppresses the caret", async function (assert) {
      await render(
        <template><DSelect @options={{ITEMS}} @showCaret={{false}} /></template>
      );

      assert
        .dom(".d-select__caret")
        .doesNotExist("the caret is hidden when @showCaret is false");
    });
  }
);

module(
  "Integration | ui-kit | select | DSelect (frame args)",
  function (hooks) {
    setupRenderingTest(hooks);

    // The same hazard as a chip's remove button, one control over: on the button and static
    // variants the yielded value is a span, so the clear button becomes the first LABELABLE
    // descendant and an enclosing label forwards its clicks straight to it. Clicking a field's
    // caption would then wipe the selection.
    test("a surrounding label does not clear the value", async function (assert) {
      await render(
        <template>
          <label class="field-label">
            <span class="field-text">Choice</span>
            <FrameHost @clearMode="button" @value={{1}} @variant="button" />
          </label>
        </template>
      );

      assert.dom(".d-select__clear").exists("the clear control is present");
      assert.strictEqual(
        find(".field-label").control,
        find(".d-select__label-sink"),
        "the label's control is the sink, not the clear button"
      );

      await click(".field-text");
      assert
        .dom(".d-select__value")
        .hasText("Apple", "clicking the label's text keeps the selection");
    });

    // The panel is portaled out of the trigger, so anything a consumer puts in a footer sits
    // outside an enclosing label and cannot be reached by its click forwarding.
    test("a surrounding label cannot reach a footer button", async function (assert) {
      let footerClicks = 0;
      const onFooter = () => (footerClicks += 1);

      await render(
        <template>
          <label class="field-label">
            <span class="field-text">Choice</span>
            <DSelect @identifier="test-footer" @options={{ITEMS}} @value={{1}}>
              <:footer>
                <button
                  class="footer-action"
                  type="button"
                  {{on "click" onFooter}}
                >
                  Act
                </button>
              </:footer>
            </DSelect>
          </label>
        </template>
      );

      await click("[role='combobox']");
      assert.dom(".footer-action").exists("the footer button is rendered");

      await click(".field-text");
      assert.strictEqual(
        footerClicks,
        0,
        "the label never activates a control inside the panel"
      );
    });

    // Taking the label association is only half the job: having taken it, the sink owes the
    // field the behaviour a label normally provides.
    test("a surrounding label focuses the query input without opening the panel", async function (assert) {
      await render(
        <template>
          <label class="field-label">
            <span class="field-text">Choice</span>
            <FrameHost @value={{1}} />
          </label>
        </template>
      );

      await click(".field-text");
      assert.strictEqual(
        document.activeElement,
        find(".d-select__input"),
        "the query input takes focus"
      );
      assert
        .dom("[role='listbox']")
        .doesNotExist("clicking the caption does not open the panel");
    });

    // Focus alone would leave the caret wherever a programmatic focus drops it, and the
    // overtype select-all that a keyboard focus performs is wrong for a pointer. Rendered
    // without a selection block so the input carries the label text to put a caret in.
    test("a surrounding label places the caret rather than selecting the label", async function (assert) {
      await render(
        <template>
          <label class="field-label">
            <span class="field-text">Choice</span>
            <DSelect @identifier="test-caret" @options={{ITEMS}} @value={{1}} />
          </label>
        </template>
      );

      await click(".field-text");
      const input = find(".d-select__input");
      assert.strictEqual(input.value, "Apple", "the input shows the selection");
      // Asserted together: an untouched input already reports a collapsed caret at the end,
      // so the selection assertions only mean something once focus has actually landed.
      assert.strictEqual(document.activeElement, input, "the input has focus");
      assert.strictEqual(
        input.selectionStart,
        input.value.length,
        "the caret sits after the label"
      );
      assert.strictEqual(
        input.selectionEnd,
        input.value.length,
        "nothing is selected for overtype"
      );
    });

    // The button and static variants have no inner input, so the controller is the trigger.
    test("a surrounding label focuses a button trigger", async function (assert) {
      await render(
        <template>
          <label class="field-label">
            <span class="field-text">Choice</span>
            <FrameHost @value={{1}} @variant="button" />
          </label>
        </template>
      );

      await click(".field-text");
      assert.strictEqual(
        document.activeElement,
        find(".d-select__trigger"),
        "the trigger takes focus"
      );
    });

    test("a surrounding label does not focus a disabled select", async function (assert) {
      await render(
        <template>
          <label class="field-label">
            <span class="field-text">Choice</span>
            <FrameHost @disabled={{true}} @value={{1}} />
          </label>
        </template>
      );

      await click(".field-text");
      assert.false(
        find(".d-select").contains(document.activeElement),
        "focus stays outside a locked control"
      );
    });

    test(`@clearMode="button" shows a clear control only when there is a value, and clearing it does not open the menu`, async function (assert) {
      await render(
        <template><FrameHost @clearMode="button" @value={{1}} /></template>
      );

      assert
        .dom(".d-select__clear")
        .exists("the clear control shows while a value is selected")
        .hasAria(
          "label",
          "Clear selection",
          "single-select names it 'Clear selection'"
        );

      await click(".d-select__clear");

      assert
        .dom(".d-select__clear")
        .doesNotExist("clearing removes the value, so the control hides");
      assert
        .dom("[role='listbox']")
        .doesNotExist("the clear click does not bubble up to open the overlay");
    });

    test(`@clearMode="button" shows no control when nothing is selected`, async function (assert) {
      await render(<template><FrameHost @clearMode="button" /></template>);

      assert
        .dom(".d-select__clear")
        .doesNotExist("no clear control while the selection is empty");
    });

    test(`@clearMode="button" stays out of the tab order and restores trigger focus after pointer clearing`, async function (assert) {
      await render(
        <template>
          <FrameHost @clearMode="button" @value={{1}} @variant="static" />
        </template>
      );

      assert
        .dom(".d-select__clear")
        .hasAttribute(
          "tabindex",
          "-1",
          "the pointer affordance is not a tab stop"
        );

      await click(".d-select__clear");

      assert
        .dom(".d-select__trigger")
        .isFocused("focus returns to the static combobox controller");
    });

    test(`@clearMode="button" on multi clears every chip and names itself 'Clear all'`, async function (assert) {
      await render(
        <template>
          <FrameHost
            @clearMode="button"
            @multiple={{true}}
            @value={{array 1 2}}
          />
        </template>
      );

      assert.dom(".d-select__chip").exists({ count: 2 }, "two chips to start");
      assert
        .dom(".d-select__clear")
        .hasAria("label", "Clear all", "multi-select names it 'Clear all'");

      await click(".d-select__clear");

      assert.dom(".d-select__chip").doesNotExist("clearing removes every chip");
    });

    test(`@clearMode="button" clears a static control from the keyboard (Delete)`, async function (assert) {
      await render(
        <template>
          <FrameHost @clearMode="button" @value={{1}} @variant="static" />
        </template>
      );

      const trigger = find("[role='combobox']");
      await focus(trigger);
      await triggerKeyEvent(trigger, "keydown", "Delete");

      assert
        .dom(".d-select__value")
        .doesNotExist("Delete on the closed control empties the selection");
      assert
        .dom("[role='listbox']")
        .doesNotExist("the keyboard clear does not open the overlay");
    });

    test(`@clearMode="button" clears a single typeahead from the keyboard once the query is empty`, async function (assert) {
      await render(
        <template><FrameHost @clearMode="button" @value={{1}} /></template>
      );

      const input = find("[role='combobox']");
      await fillIn(input, "");
      await triggerKeyEvent(input, "keydown", "Backspace");

      assert
        .dom("[role='combobox']")
        .hasValue(
          "",
          "Backspace on the empty query clears the single selection"
        );
    });

    test("@icon renders a leading decorative icon", async function (assert) {
      await render(
        <template>
          <FrameHost @icon="tag" @value={{1}} @variant="static" />
        </template>
      );

      assert
        .dom(".d-select__leading-icon")
        .exists("the leading icon renders")
        .hasClass("d-icon-tag", "it is the requested glyph");
    });

    test("@caretIcon hash swaps the caret between the open and closed glyphs", async function (assert) {
      await render(
        <template>
          <FrameHost
            @caretIcon={{hash open="chevron-up" closed="chevron-down"}}
            @value={{1}}
            @variant="static"
          />
        </template>
      );

      assert
        .dom(".d-select__caret")
        .hasClass("d-icon-chevron-down", "closed shows the closed glyph");

      await click("[role='combobox']");

      assert
        .dom(".d-select__caret")
        .hasClass("d-icon-chevron-up", "open swaps to the open glyph");
    });

    test("@caretIcon string uses one glyph in both states", async function (assert) {
      await render(
        <template>
          <FrameHost @caretIcon="caret-down" @value={{1}} @variant="static" />
        </template>
      );

      assert.dom(".d-select__caret").hasClass("d-icon-caret-down");

      await click("[role='combobox']");

      assert
        .dom(".d-select__caret")
        .hasClass("d-icon-caret-down", "the same glyph stays while open");
    });

    test("@caretIcon with only an open glyph falls back to the default closed glyph", async function (assert) {
      await render(
        <template>
          <FrameHost
            @caretIcon={{hash open="chevron-up"}}
            @value={{1}}
            @variant="static"
          />
        </template>
      );

      assert
        .dom(".d-select__caret")
        .hasClass(
          "d-icon-angle-down",
          "the missing closed side uses the default"
        );

      await click("[role='combobox']");

      assert
        .dom(".d-select__caret")
        .hasClass("d-icon-chevron-up", "the supplied open side is preserved");
    });

    test("@caretIcon with only a closed glyph falls back to the default open glyph", async function (assert) {
      await render(
        <template>
          <FrameHost
            @caretIcon={{hash closed="chevron-down"}}
            @value={{1}}
            @variant="static"
          />
        </template>
      );

      assert
        .dom(".d-select__caret")
        .hasClass(
          "d-icon-chevron-down",
          "the supplied closed side is preserved"
        );

      await click("[role='combobox']");

      assert
        .dom(".d-select__caret")
        .hasClass("d-icon-angle-up", "the missing open side uses the default");
    });

    test("the caret remains the last trigger child when a clear control is present", async function (assert) {
      await render(
        <template>
          <FrameHost @clearMode="button" @value={{1}} />
          <FrameHost @clearMode="button" @value={{1}} @variant="button" />
          <FrameHost @clearMode="button" @value={{1}} @variant="static" />
          <FrameHost
            @clearMode="button"
            @multiple={{true}}
            @value={{array 1 2}}
          />
        </template>
      );

      for (const trigger of findAll(".d-select__trigger")) {
        assert.true(
          trigger.lastElementChild?.classList.contains("d-select__caret"),
          "the caret is the trigger's last element child"
        );
        assert.true(
          trigger.lastElementChild?.previousElementSibling?.classList.contains(
            "d-select__clear"
          ),
          "the clear button immediately precedes the caret"
        );
      }
    });

    test("on mobile, the clear button sits beside the caret however short the value", async function (assert) {
      forceMobile();
      await render(
        <template>
          <div style="width: 400px">
            <FrameHost @clearMode="button" @value={{1}} />
          </div>
        </template>
      );

      const trigger = find(".d-select__trigger");
      // The fixture is scaled, so rects are converted back to CSS pixels.
      const scale = trigger.getBoundingClientRect().width / trigger.offsetWidth;
      const gap =
        (find(".d-select__caret").getBoundingClientRect().left -
          find(".d-select__clear").getBoundingClientRect().right) /
        scale;

      assert.true(
        gap < 10,
        `the clear button is not pushed away from the caret (${gap}px apart)`
      );
    });

    test("on mobile, the sheet's rows keep a gutter from its edges", async function (assert) {
      forceMobile();
      await render(<template><FrameHost @variant="typeahead" /></template>);
      await click(".d-select__trigger");

      const panel = find(".fk-d-menu-modal .d-select__panel");
      const option = find(".fk-d-menu-modal [role='option']");
      // The fixture is scaled, so rects are converted back to CSS pixels.
      const scale = panel.getBoundingClientRect().width / panel.offsetWidth;
      const panelRect = panel.getBoundingClientRect();
      const optionRect = option.getBoundingClientRect();
      const start = (optionRect.left - panelRect.left) / scale;
      const end = (panelRect.right - optionRect.right) / scale;

      assert.true(
        start >= 2,
        `the row starts off the sheet's edge (${start}px)`
      );
      assert.true(end >= 2, `the row ends off the sheet's edge (${end}px)`);
    });

    test("a single static or button trigger is as wide as its value, and the others fill the field", async function (assert) {
      const items = [
        { id: 1, name: "Short" },
        {
          id: 2,
          name: "A held value much longer than the field it sits in, which is only 400 pixels wide",
        },
      ];
      const variant = tracked("static");
      const multiple = tracked(false);
      const value = tracked(1);
      await render(
        <template>
          <div class="field" style="width: 400px">
            <DSelect
              @identifier="test-select"
              @multiple={{multiple.value}}
              @options={{items}}
              @value={{value.value}}
              @variant={{variant.value}}
            />
          </div>
        </template>
      );
      const field = find(".field").offsetWidth;
      const width = () => find(".d-select__trigger").offsetWidth;

      for (const name of ["static", "button"]) {
        variant.value = name;
        value.value = 1;
        await settled();
        assert.true(
          width() < field / 2,
          `a ${name} trigger fits a short value (${width()}px of ${field}px)`
        );

        value.value = 2;
        await settled();
        assert.strictEqual(
          width(),
          field,
          `a ${name} trigger holding a long value stops at the field's width`
        );
      }

      variant.value = "typeahead";
      value.value = 1;
      await settled();
      assert.strictEqual(width(), field, "a typeahead fills the field");

      variant.value = "static";
      multiple.value = true;
      value.value = [1];
      await settled();
      assert.strictEqual(width(), field, "a multiple static fills the field");
    });

    test("a call site's own width rule still sizes a static trigger", async function (assert) {
      const style = document.createElement("style");
      style.textContent = ".sized-select .d-select__trigger { width: 300px; }";
      document.head.append(style);
      try {
        await render(
          <template>
            <div class="sized-select" style="width: 400px">
              <DSelect
                @identifier="test-select"
                @options={{ITEMS}}
                @value={{1}}
                @variant="static"
              />
            </div>
          </template>
        );

        assert.strictEqual(find(".d-select__trigger").offsetWidth, 300);
      } finally {
        style.remove();
      }
    });

    test("a held value too long to fit runs up to the clear button, with no room kept for typing", async function (assert) {
      const items = [
        { id: 1, name: "A held value much longer than the field it sits in" },
      ];
      await render(
        <template>
          <div style="width: 240px">
            <DSelect
              @clearMode="button"
              @identifier="test-select"
              @options={{items}}
              @value={{1}}
            >
              <:selection as |option|>
                {{~option.record.name~}}
              </:selection>
            </DSelect>
          </div>
        </template>
      );

      const trigger = find(".d-select__trigger");
      // The fixture is scaled, so rects are converted back to CSS pixels.
      const scale = trigger.getBoundingClientRect().width / trigger.offsetWidth;
      const gap =
        (find(".d-select__clear").getBoundingClientRect().left -
          find(".d-select__presentation").getBoundingClientRect().right) /
        scale;

      assert.true(
        gap < 10,
        `the value is not cut short by the empty query input (${gap}px before the clear button)`
      );
    });

    test("a drawn held value keeps the field's width when it takes focus", async function (assert) {
      const items = [{ id: 1, name: "Trailblazer" }];
      await render(
        <template>
          <div style="display: inline-flex">
            <DSelect @identifier="test-select" @options={{items}} @value={{1}}>
              <:selection as |option|>
                <span class="held-mark">*</span>
                {{~option.record.name~}}
              </:selection>
            </DSelect>
          </div>
        </template>
      );

      const trigger = find(".d-select__trigger");
      const atRest = trigger.offsetWidth;
      assert.dom(".held-mark", trigger).exists("the held value is drawn");

      await focus(".d-select__input");
      assert
        .dom(".held-mark", trigger)
        .doesNotExist("focus moves the value into the input");

      assert.strictEqual(
        atRest,
        trigger.offsetWidth,
        "a field that sizes to its content is as wide at rest as with focus"
      );
    });

    test("@disabled makes the control inert: not focusable, cannot open, no clear", async function (assert) {
      await render(
        <template>
          <FrameHost
            @clearMode="button"
            @disabled={{true}}
            @value={{1}}
            @variant="static"
          />
        </template>
      );

      assert
        .dom("[role='combobox']")
        .hasAria("disabled", "true", "the control is marked aria-disabled")
        .doesNotHaveAttribute("tabindex", "and dropped from the tab order");
      assert
        .dom(".d-select__clear")
        .doesNotExist("a disabled control offers no clear affordance");

      await click("[role='combobox']");
      assert
        .dom("[role='listbox']")
        .doesNotExist("a disabled control does not open");
    });

    test("@disabled sets the native attribute on the typeahead input", async function (assert) {
      await render(
        <template><FrameHost @disabled={{true}} @value={{1}} /></template>
      );

      assert
        .dom("[role='combobox']")
        .isDisabled("the input carries native disabled");
    });

    test("@disabled makes multi chip removal inert and blocks pointer opening", async function (assert) {
      await render(
        <template>
          <FrameHost
            @disabled={{true}}
            @multiple={{true}}
            @value={{array 1 2}}
          />
        </template>
      );

      const removeButton = find(".d-select__chip-remove");
      assert
        .dom(removeButton)
        .isNotDisabled("the chip remains focusable")
        .hasAria("disabled", "true", "removal is unavailable");

      await click(".d-select__trigger");

      assert
        .dom(".d-select__chip")
        .exists({ count: 2 }, "the disabled selection remains unchanged");
      assert
        .dom("[role='listbox']")
        .doesNotExist("the locked multi select stays closed");
    });

    test("@readonly stays focusable but cannot open or edit", async function (assert) {
      await render(
        <template>
          <FrameHost @readonly={{true}} @value={{1}} @variant="static" />
        </template>
      );

      assert
        .dom("[role='combobox']")
        .hasAria("readonly", "true", "the control is marked aria-readonly")
        .hasAttribute("tabindex", "0", "yet stays in the tab order");

      await click("[role='combobox']");
      assert
        .dom("[role='listbox']")
        .doesNotExist("a readonly control does not open");
    });

    test("@readonly sets the native attribute on the typeahead input", async function (assert) {
      await render(
        <template><FrameHost @readonly={{true}} @value={{1}} /></template>
      );

      assert
        .dom("[role='combobox']")
        .hasAttribute("readonly", "", "the input carries native readonly")
        .isNotDisabled("readonly is not disabled");
    });

    test("@readonly typeahead preserves its selected value and ignores keyboard open or typing", async function (assert) {
      await render(
        <template><FrameHost @readonly={{true}} @value={{1}} /></template>
      );

      const input = find("[role='combobox']");
      assert
        .dom(".d-select__presentation")
        .hasText("Apple", "the selected value remains readable");

      await focus(input);
      assert.dom(input).isFocused("the readonly input can receive focus");

      await triggerKeyEvent(input, "keydown", "ArrowDown");
      await triggerKeyEvent(input, "keydown", "X");

      assert
        .dom("[role='listbox']")
        .doesNotExist("ArrowDown does not open the readonly select");
      assert
        .dom(".d-select__presentation")
        .hasText("Apple", "typing does not replace the selected presentation");
    });

    test("@readonly blocks ArrowLeft navigation into multi chips", async function (assert) {
      await render(
        <template>
          <FrameHost
            @multiple={{true}}
            @readonly={{true}}
            @value={{array 1 2}}
          />
        </template>
      );

      const input = find("[role='combobox']");
      await focus(input);
      await triggerKeyEvent(input, "keydown", "ArrowLeft");

      assert
        .dom(input)
        .isFocused("ArrowLeft cannot move focus into disabled chip controls");

      assert
        .dom("[role='listbox']")
        .doesNotExist("chip navigation does not open the locked menu");
      assert
        .dom(".d-select__chip")
        .exists({ count: 2 }, "the locked selection remains unchanged");
    });

    test("a lock toggled off after mount restores pointer opening", async function (assert) {
      class ToggleHost extends Component {
        @tracked locked = true;

        @action
        unlock() {
          this.locked = false;
        }

        <template>
          <button class="unlock" type="button" {{on "click" this.unlock}}>
            unlock
          </button>
          <DSelect
            @disabled={{this.locked}}
            @identifier="test-select"
            @options={{ITEMS}}
            @value={{1}}
            @variant="static"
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

      await render(<template><ToggleHost /></template>);

      await click("[role='combobox']");
      assert
        .dom("[role='listbox']")
        .doesNotExist("locked at mount, a pointer click does not open");

      await click(".unlock");
      await click("[role='combobox']");
      assert
        .dom("[role='listbox']")
        .exists(
          "once the lock clears, pointer opening works even though DMenu wired its listeners at mount"
        );
    });
  }
);

module("Integration | ui-kit | DSelect (trigger display)", function (hooks) {
  setupRenderingTest(hooks);

  hooks.afterEach(function () {
    resetOnerror();
  });

  // Form integration hangs on these landing where `role="combobox"` actually is, which differs
  // by variant. Passed as plain attributes they would settle on the wrapper instead, where a
  // `<label for>` resolves to nothing and a description is never announced.
  test("@id, @describedBy and @invalid land on the combobox element", async function (assert) {
    await render(
      <template>
        <div id="hint">Pick your language</div>
        <DSelect
          class="typeahead"
          @describedBy="hint"
          @id="lang"
          @invalid={{true}}
          @options={{ITEMS}}
        />
        <DSelect
          class="static"
          @describedBy="hint"
          @id="lang-static"
          @invalid={{true}}
          @options={{ITEMS}}
          @texts={{hash ariaLabel="Language"}}
          @variant="static"
        />
      </template>
    );

    assert
      .dom(".typeahead input[role='combobox']")
      .hasAttribute("id", "lang", "the typeahead carries them on its input")
      .hasAttribute(
        "aria-describedby",
        /^\S+-placeholder hint$/,
        "after the copy of its placeholder"
      )
      .hasAttribute("aria-invalid", "true");
    assert
      .dom(".static[role='combobox']")
      .hasAttribute(
        "id",
        "lang-static",
        "a static trigger carries them on its root"
      )
      .hasAttribute("aria-describedby", "hint")
      .hasAttribute("aria-invalid", "true");
    assert
      .dom(".typeahead.d-select")
      .doesNotHaveAttribute(
        "id",
        "and never on the wrapper, which owns no role"
      );
  });

  // The component describes its own state through the same attribute, so a consumer value has to
  // be merged rather than substituted: whichever side won, the other's description would vanish
  // silently, audible only to someone using a screen reader.
  test("@describedBy is merged with the component's own description", async function (assert) {
    await render(
      <template>
        <div id="hint">Required</div>
        <DSelect
          @describedBy="hint"
          @multiple={{true}}
          @options={{ITEMS}}
          @value={{array 1}}
        />
      </template>
    );

    const described = find("input[role='combobox']").getAttribute(
      "aria-describedby"
    );
    assert.true(
      described.split(" ").length > 1,
      `both descriptions survive: ${described}`
    );
    assert.true(
      described.split(" ").includes("hint"),
      "the consumer's description is present"
    );
  });

  // A bare `disabled` attribute is inert on a div, so without this the control renders fully
  // interactive while reading as configured — the failure is silent in both directions.
  test("a bare disabled attribute fires a debug assertion", async function (assert) {
    let fired = false;
    setupOnerror((error) => {
      fired = true;
      assert.true(
        error.message.includes("`disabled` is an argument, not an attribute"),
        "the assertion names the mistake"
      );
    });

    await render(
      <template><DSelect disabled={{true}} @options={{ITEMS}} /></template>
    );

    assert.true(fired, "the debug assertion fired");
  });

  test("@iconOnly suppresses the label on a static single-select", async function (assert) {
    await render(
      <template>
        <DSelect
          @icon="gear"
          @iconOnly={{true}}
          @options={{ITEMS}}
          @texts={{hash ariaLabel="Settings"}}
          @value={{2}}
          @variant="static"
        />
      </template>
    );

    assert
      .dom(".d-select__trigger.--icon-only")
      .exists("the trigger opts into the icon-only layout");
    assert
      .dom(".d-select__leading-icon.d-icon-gear")
      .exists("the leading icon renders");
    assert.dom(".d-select__caret").exists("the caret still renders by default");
    assert
      .dom(".d-select__value")
      .doesNotExist("the selected value text is suppressed");
    assert
      .dom(".d-select__placeholder")
      .doesNotExist("no placeholder text renders either");
  });

  test("@iconOnly also applies to the button variant", async function (assert) {
    await render(
      <template>
        <DSelect
          @icon="gear"
          @iconOnly={{true}}
          @options={{ITEMS}}
          @texts={{hash ariaLabel="Settings"}}
          @variant="button"
        />
      </template>
    );

    assert.dom(".d-select__trigger.--icon-only").exists();
    assert.dom(".d-select__leading-icon.d-icon-gear").exists();
    assert.dom(".d-select__value").doesNotExist();
    assert.dom(".d-select__placeholder").doesNotExist();
  });

  test("the icon-only trigger's accessible name comes from @label", async function (assert) {
    await render(
      <template>
        <DSelect
          @icon="gear"
          @iconOnly={{true}}
          @options={{ITEMS}}
          @texts={{hash ariaLabel="Settings"}}
          @variant="static"
        />
      </template>
    );

    assert
      .dom("[role='combobox']")
      .hasAttribute(
        "aria-label",
        "Settings",
        "the label-less trigger is named by @label for assistive tech"
      );
  });

  test("an icon-only static trigger names its value, since it shows none", async function (assert) {
    const held = tracked(2);
    await render(
      <template>
        <DSelect
          @icon="gear"
          @iconOnly={{true}}
          @options={{ITEMS}}
          @texts={{hash ariaLabel="Settings"}}
          @value={{held.value}}
          @variant="static"
        />
      </template>
    );

    assert.dom("[role='combobox']").hasAria("label", "Settings, Banana");

    held.value = 1;
    await settled();

    assert
      .dom("[role='combobox']")
      .hasAria("label", "Settings, Apple", "the name follows the value");
  });

  test("@iconOnly is inert on the typeahead variant (editable input keeps its label)", async function (assert) {
    await render(
      <template>
        <DSelect
          @icon="gear"
          @iconOnly={{true}}
          @options={{ITEMS}}
          @texts={{hash ariaLabel="Fruit"}}
          @value={{2}}
          @variant="typeahead"
        />
      </template>
    );

    assert
      .dom(".d-select__trigger.--icon-only")
      .doesNotExist("an editable typeahead cannot be icon-only");
    assert
      .dom("[role='combobox']")
      .hasValue("Banana", "the selected value still shows in the input");
  });

  test("@iconOnly is inert on a multi-select (chips are the display)", async function (assert) {
    await render(
      <template>
        <DSelect
          @icon="gear"
          @iconOnly={{true}}
          @multiple={{true}}
          @options={{ITEMS}}
          @texts={{hash ariaLabel="Fruits"}}
          @value={{array 2}}
        />
      </template>
    );

    assert
      .dom(".d-select__trigger.--icon-only")
      .doesNotExist("a multi-select shows chips, so it is never icon-only");
    assert
      .dom(".d-select__chip")
      .exists({ count: 1 }, "the selection chip still renders");
  });

  test("a single string @icon still renders one leading icon alongside the label", async function (assert) {
    await render(
      <template>
        <DSelect
          @icon="gear"
          @options={{ITEMS}}
          @texts={{hash ariaLabel="Fruit"}}
          @value={{2}}
          @variant="static"
        />
      </template>
    );

    assert
      .dom(".d-select__leading-icon")
      .exists({ count: 1 }, "a scalar @icon renders a single leading icon");
    assert
      .dom(".d-select__value")
      .hasText("Banana", "the label still renders when not icon-only");
  });

  test("@iconOnly without @label is ignored with a warning", async function (assert) {
    const warn = sinon.stub(console, "warn");

    try {
      await render(
        <template>
          <DSelect
            @iconOnly={{true}}
            @options={{ITEMS}}
            @value={{2}}
            @variant="static"
          />
        </template>
      );

      assert
        .dom(".d-select__trigger.--icon-only")
        .doesNotExist("the trigger keeps its text layout");
      assert.dom(".d-select__value").hasText("Banana", "the value shows");
      assert.true(
        warn.calledWithMatch("iconOnly"),
        "a warning names the ignored option"
      );
    } finally {
      warn.restore();
    }
  });

  test("an icon-only dropdown is not constrained to the narrow trigger width", async function (assert) {
    await render(
      <template>
        <DSelect
          @icon="gear"
          @iconOnly={{true}}
          @options={{ITEMS}}
          @texts={{hash ariaLabel="Pick"}}
          @variant="static"
        />
      </template>
    );

    const trigger = find(".d-select__trigger.--icon-only");
    await click("[role='combobox']");

    assert
      .dom(".d-select__panel [role='option']")
      .exists("the dropdown renders its options");
    assert.true(
      find(".d-select__panel").offsetWidth > trigger.offsetWidth,
      "the option panel is wider than the compact icon-only trigger, so labels are not clipped"
    );
  });
});

module(
  "Integration | ui-kit | select | DSelect (panel filter naming)",
  function (hooks) {
    setupRenderingTest(hooks);

    // The button variant's trigger is a disclosure, so the in-panel filter is the first thing a
    // reader lands on after opening. Without a name it announces as a bare edit field and the
    // reader is never told what it filters — the placeholder is a last-resort name source that
    // screen readers treat inconsistently.
    test("the in-panel filter input carries the field's accessible name", async function (assert) {
      await render(
        <template>
          <DSelect
            @identifier="test-select"
            @options={{ITEMS}}
            @texts={{hash ariaLabel="Category"}}
            @variant="button"
          />
        </template>
      );
      await click(".d-select__trigger");

      assert
        .dom("input.d-select__filter")
        .hasAttribute(
          "aria-label",
          "Category",
          "the filter names the field it narrows"
        );
    });
  }
);

module(
  "Integration | ui-kit | select | DSelect (control trigger naming)",
  function (hooks) {
    setupRenderingTest(hooks);

    // An author-supplied name REPLACES name-from-contents on `role="button"`, so labelling the
    // trigger with the field name alone made the chosen value unspeakable: a category picker
    // holding "Banana" announced only "Category, button".
    test("a button control trigger announces the field and its current value", async function (assert) {
      await render(
        <template>
          <DSelect
            @identifier="test-select"
            @options={{ITEMS}}
            @texts={{hash ariaLabel="Category"}}
            @value={{2}}
            @variant="button"
          />
        </template>
      );

      assert
        .dom(".d-select__trigger")
        .hasAttribute(
          "aria-label",
          "Category, Banana",
          "the name carries both the field and the held value"
        );
    });

    test("a control trigger with no value announces just the field", async function (assert) {
      await render(
        <template>
          <DSelect
            @identifier="test-select"
            @options={{ITEMS}}
            @texts={{hash ariaLabel="Category"}}
            @variant="static"
          />
        </template>
      );

      assert
        .dom(".d-select__trigger")
        .hasAttribute(
          "aria-label",
          "Category",
          "an empty select names only the field"
        );
    });
  }
);

module(
  "Integration | ui-kit | select | DSelect (keyboard clear parity)",
  function (hooks) {
    setupRenderingTest(hooks);

    // select-kit clears on Backspace-with-an-empty-filter unconditionally
    // (select-kit-filter.gjs), and DSelect's own multi path already matches it. Gating only the
    // single path behind the clear control left a picker a reader could reach a value in but not leave.
    test("Backspace on an empty query clears a single selection in the default clear mode", async function (assert) {
      await render(<template><Host @value={{2}} /></template>);

      await click("[role='combobox']");
      await fillIn("[role='combobox']", "");
      await triggerKeyEvent("[role='combobox']", "keydown", "Backspace");

      assert
        .dom("[role='listbox']")
        .exists("the list is still open after clearing");
      assert
        .dom("[role='option'][aria-selected='true']")
        .doesNotExist("the held value is gone, matching select-kit's gesture");
    });

    test("Backspace with text still in the query only edits the query", async function (assert) {
      await render(<template><Host @value={{2}} /></template>);

      await click("[role='combobox']");
      await fillIn("[role='combobox']", "Ban");
      await triggerKeyEvent("[role='combobox']", "keydown", "Backspace");

      assert
        .dom("[role='option'][aria-selected='true']")
        .exists("a non-empty query means Backspace is ordinary text editing");
    });

    // The typeahead merges the value display and the query into ONE field, so unlike select-kit
    // (whose filter is a separate, always-empty input) the query is not empty while a value is
    // shown. Clearing is therefore a two-step gesture: empty the field, then Backspace.
    test("the typeahead input holds the label, so clearing takes emptying it first", async function (assert) {
      await render(<template><Host @value={{2}} /></template>);
      await click("[role='combobox']");

      assert
        .dom("[role='combobox']")
        .hasValue(
          "Banana",
          "the input shows the held value, not an empty query"
        );

      await triggerKeyEvent("[role='combobox']", "keydown", "Backspace");
      assert
        .dom("[role='option'][aria-selected='true']")
        .exists("a Backspace aimed at the label text is ordinary editing");

      await fillIn("[role='combobox']", "");
      await triggerKeyEvent("[role='combobox']", "keydown", "Backspace");
      assert
        .dom("[role='option'][aria-selected='true']")
        .doesNotExist("once the query is empty, Backspace clears the value");
    });
  }
);

module(
  "Integration | ui-kit | select | DSelect (control variant keyboard clear)",
  function (hooks) {
    setupRenderingTest(hooks);

    // The control variants have no text input, so the closed trigger IS the empty-query state.
    // Gating their Backspace behind the clear control left a static select with no way out at all —
    // not even the two-step gesture the typeahead offers.
    test("Backspace on a closed static trigger clears the value in the default clear mode", async function (assert) {
      await render(
        <template><Host @value={{2}} @variant="static" /></template>
      );

      await focus(".d-select__trigger");
      await triggerKeyEvent(".d-select__trigger", "keydown", "Backspace");

      assert
        .dom(".d-select__placeholder")
        .exists("the trigger falls back to its placeholder once cleared");
    });

    test("Delete on a closed button trigger clears the value in the default clear mode", async function (assert) {
      await render(
        <template><Host @value={{2}} @variant="button" /></template>
      );

      await focus(".d-select__trigger");
      await triggerKeyEvent(".d-select__trigger", "keydown", "Delete");

      assert
        .dom(".d-select__placeholder")
        .exists("the same gesture works on the disclosure trigger");
    });

    // Clearing a single select has no other signal: the row leaves the list's selected state and
    // the trigger's accessible name changes, neither of which a reader is reliably told about.
    test("clearing a single selection is announced", async function (assert) {
      const announce = sinon.spy(
        getOwner(this).lookup("service:a11y"),
        "announce"
      );

      await render(
        <template><Host @value={{2}} @variant="static" /></template>
      );

      await focus(".d-select__trigger");
      await triggerKeyEvent(".d-select__trigger", "keydown", "Backspace");

      assert.strictEqual(
        announce.withArgs(i18n("d_select.selection_cleared"), "polite")
          .callCount,
        1,
        "the reader is told the value is gone"
      );
    });
  }
);

/** Controlled selection with asynchronous and variant inputs for strip coverage. */
class SupplementalStripHost extends Component {
  @tracked value = this.args.value ?? [];

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @clearMode="button"
      @maximum={{@maximum}}
      @multiple={{true}}
      @onChange={{this.onChange}}
      @options={{@options}}
      @resolveValues={{@resolveValues}}
      @texts={{hash ariaLabel="Fruit"}}
      @value={{this.value}}
      @variant={{@variant}}
    />
  </template>
}

module(
  "Integration | ui-kit | select | DSelect (selection strip details)",
  function (hooks) {
    setupRenderingTest(hooks);

    for (const key of ["Enter", " "]) {
      test(`${key === " " ? "Space" : key} removes once and focuses the input`, async function (assert) {
        forceMobile();
        await render(
          <template>
            <SupplementalStripHost @options={{ITEMS}} @value={{array 1 2 3}} />
          </template>
        );
        await click(".d-select__trigger");
        const buttons = findAll(".d-select__panel .d-select__chip-remove");
        buttons[2].focus();
        await triggerKeyEvent(buttons[2], "keydown", key);
        await click(buttons[2]);
        assert
          .dom(".d-select__panel .d-select__chip-remove")
          .exists({ count: 2 }, "one item was removed");
        assert.strictEqual(
          document.activeElement,
          find(".d-select__filter"),
          "activation returns to the input"
        );
      });
    }

    test("pointer removal keeps query focus", async function (assert) {
      forceMobile();
      await render(
        <template>
          <SupplementalStripHost @options={{ITEMS}} @value={{array 1 2}} />
        </template>
      );
      await click(".d-select__trigger");
      const input = find(".fk-d-menu-modal .d-select__filter");
      input.focus();
      await click(".d-select__panel .d-select__chip-remove");
      assert.strictEqual(
        document.activeElement,
        input,
        "the keyboard's input keeps focus"
      );
      assert
        .dom(".d-select__panel .d-select__chip-remove")
        .exists({ count: 1 }, "the pointer removed the item");
    });

    for (const closeFirst of [false, true]) {
      test(`desktop blur preserves outside focus after ${closeFirst ? "Escape" : "opening"}`, async function (assert) {
        await render(
          <template>
            <Host @value={{1}} /><button
              class="outside"
              type="button"
            >Outside</button>
          </template>
        );
        await fillIn("[role='combobox']", "ban");
        if (closeFirst) {
          await triggerKeyEvent("[role='combobox']", "keydown", "Escape");
        }
        await focus(".outside");
        assert.strictEqual(
          document.activeElement,
          find(".outside"),
          "closing on blur cannot reclaim focus"
        );
        assert
          .dom(".d-select__presentation")
          .hasText(
            "Apple",
            "the unfocused field restores its selection markup"
          );
        assert.dom("[role='listbox']").doesNotExist("the menu is closed");
      });
    }

    test("Escape preserves focus already on a persistent trigger chip", async function (assert) {
      await render(
        <template>
          <SupplementalStripHost @options={{ITEMS}} @value={{array 1 2 3}} />
        </template>
      );
      await click(".d-select__trigger");
      const input = find("[role='combobox']");
      input.setSelectionRange(0, 0);
      await triggerKeyEvent(input, "keydown", "ArrowLeft");
      const chip = document.activeElement;
      assert
        .dom(chip)
        .hasClass("d-select__chip-remove", "focus entered the trigger chips");
      await triggerKeyEvent(chip, "keydown", "Escape");
      assert.dom("[role='listbox']").doesNotExist("Escape closes the menu");
      assert.strictEqual(
        document.activeElement,
        chip,
        "a surviving focused trigger chip retains focus"
      );
    });

    test("button clear after close focuses its connected trigger", async function (assert) {
      await render(
        <template>
          <SupplementalStripHost
            @options={{ITEMS}}
            @value={{array 1}}
            @variant="button"
          />
        </template>
      );
      await click(".d-select__trigger");
      await triggerKeyEvent(".d-select__filter", "keydown", "Escape");
      await click(".d-select__clear");
      assert.strictEqual(
        document.activeElement,
        find(".d-select__trigger"),
        "clear cannot focus the detached panel input"
      );
    });

    for (const variant of ["typeahead", "static"]) {
      test(`desktop ${variant} keeps its controller after close`, async function (assert) {
        await render(
          <template>
            <SupplementalStripHost
              @options={{ITEMS}}
              @value={{array 1}}
              @variant={{variant}}
            />
          </template>
        );
        await click(".d-select__trigger");
        await triggerKeyEvent("[role='combobox']", "keydown", "Escape");
        await click(".d-select__clear");
        assert.strictEqual(
          document.activeElement,
          find("[role='combobox']"),
          "the persistent controller still receives focus"
        );
        await click(".d-select__trigger");
        await triggerKeyEvent("[role='combobox']", "keydown", "ArrowDown");
        assert
          .dom("[role='combobox']")
          .hasAttribute(
            "aria-activedescendant",
            /.+/,
            "the controller still drives list navigation"
          );
        assert
          .dom(".d-select__strip")
          .doesNotExist("a local desktop list needs no strip");
      });
    }

    test("button modal orders its field, limit and results", async function (assert) {
      forceMobile();
      await render(
        <template>
          <SupplementalStripHost
            @maximum={{1}}
            @options={{ITEMS}}
            @value={{array 1}}
            @variant="button"
          />
        </template>
      );
      await click(".d-select__trigger");
      const panel = find(".fk-d-menu-modal .d-select__panel");
      assert.true(
        Boolean(panel.children[0].querySelector(".d-select__filter")),
        "the query is first"
      );
      assert.true(
        panel.children[1].matches(".d-select__limit"),
        "then the limit"
      );
      assert.true(
        Boolean(panel.children[0].querySelector(".d-select__chip-list")),
        "the field contains the held chips"
      );
      assert.true(
        Boolean(panel.children[2].querySelector("[role='listbox']")),
        "then the list"
      );
    });

    test("an empty static result set retains modal focus after the last removal", async function (assert) {
      forceMobile();
      await render(
        <template>
          <SupplementalStripHost
            @options={{(array)}}
            @value={{array 99}}
            @variant="static"
          />
        </template>
      );
      await click(".d-select__trigger");
      find(".d-select__strip button").focus();
      await triggerKeyEvent(".d-select__strip button", "keydown", "Delete");
      assert
        .dom(".d-select__strip")
        .doesNotExist("the final unresolved item was removed");
      assert.true(
        Boolean(document.activeElement.closest(".fk-d-menu-modal")),
        "focus stays in the modal even without an option"
      );
    });

    test("touch removal names omit the keyboard hint", async function (assert) {
      forceMobile();
      sinon
        .stub(this.owner.lookup("service:capabilities"), "touch")
        .get(() => true);
      await render(
        <template>
          <SupplementalStripHost @options={{ITEMS}} @value={{array 1}} />
        </template>
      );
      await click(".d-select__trigger");
      assert
        .dom(".d-select__panel .d-select__chip-remove")
        .hasAttribute(
          "aria-label",
          "Remove Apple",
          "touch users hear the item action"
        );
      assert
        .dom(".d-select__panel .d-select__chip-remove")
        .doesNotHaveAttribute(
          "aria-labelledby",
          "the keyboard hint does not override the touch name"
        );
    });

    test("long fields scroll within the panel budget and keep 24px tap targets", async function (assert) {
      forceMobile();
      const items = Array.from({ length: 40 }, (_, id) => ({
        id,
        name: `Held item ${id}`,
      }));
      const value = items.map((item) => item.id);
      await render(
        <template>
          <SupplementalStripHost @options={{items}} @value={{value}} />
        </template>
      );
      await click(".d-select__trigger");
      const strip = find(".d-select__panel .d-select__chips");
      const panel = find(".fk-d-menu-modal .d-select__panel");
      const button = find(".d-select__panel .d-select__chip-remove");
      assert.true(
        strip.scrollHeight > strip.clientHeight,
        "the strip overflows its own viewport"
      );
      assert.strictEqual(
        getComputedStyle(strip).overflowY,
        "auto",
        "the strip owns its scroll"
      );
      const probed = probeableButton(strip, 11);
      assert.true(Boolean(probed), "a chip sits clear of the field's edges");
      assert.true(
        hitsAround(probed, 11),
        "the tap target reaches 24px across without growing the chip"
      );
      assert.strictEqual(
        button.closest(".d-select__chip").offsetHeight,
        button.closest(".d-select__chip").querySelector(".d-select__chip-label")
          .offsetHeight,
        "the chip is only as tall as its label"
      );
      assert.true(
        panel.offsetHeight <= parseFloat(getComputedStyle(panel).maxHeight) + 1,
        "input, strip and list fit the panel budget"
      );
    });

    test("wrapped chip rows sit more than 24px apart whatever the type's line height", async function (assert) {
      forceMobile();
      const items = Array.from({ length: 40 }, (_, id) => ({
        id,
        name: `Held item ${id}`,
      }));
      const value = items.map((item) => item.id);
      await render(
        <template>
          <SupplementalStripHost @options={{items}} @value={{value}} />
        </template>
      );
      await click(".d-select__trigger");
      const strip = find(".d-select__panel .d-select__chips");
      // An 18px line at 16px, as some fonts give for a normal line height, puts the 24px
      // remove targets of neighbouring rows edge to edge on a 0.375em gap.
      strip.style.fontSize = "16px";
      strip.style.lineHeight = "18px";
      const chip = strip.querySelector(".d-select__chip");
      const scale = chip.getBoundingClientRect().height / chip.offsetHeight;
      const tops = [
        ...new Set(
          [...strip.querySelectorAll(".d-select__chip")].map(
            (each) => each.getBoundingClientRect().top / scale
          )
        ),
      ].sort((a, b) => a - b);

      assert.true(tops.length > 1, "the chips wrap");
      assert.true(
        tops[1] - tops[0] > 24,
        `rows are ${tops[1] - tops[0]}px apart`
      );
    });

    test("chip focus suppresses the active option's second indicator", async function (assert) {
      forceMobile();
      await render(
        <template>
          <SupplementalStripHost @options={{ITEMS}} @value={{array 1}} />
        </template>
      );
      await click(".d-select__trigger");
      const option = find(".d-select__option.--active");
      assert.true(Boolean(option), "the query has an active result");
      find(".d-select__panel .d-select__chip-remove").focus();
      assert.strictEqual(
        getComputedStyle(option).outlineStyle,
        "none",
        "only the strip shows the focus indicator"
      );
      await settled();
      assert
        .dom(".d-select__option.--active")
        .doesNotExist("no row stays active while a chip has focus");
      find(".fk-d-menu-modal .d-select__filter").focus();
      await triggerKeyEvent(".d-select__filter", "keydown", "ArrowDown");
      assert.notStrictEqual(
        getComputedStyle(find(".d-select__option.--active")).outlineStyle,
        "none",
        "the result indicator returns with query navigation"
      );
    });

    test("pending field items have no buttons and unresolved items remain removable", async function (assert) {
      forceMobile();
      let resolve;
      const response = new Promise((done) => (resolve = done));
      const resolveValues = () => response;
      const rendering = render(
        <template>
          <SupplementalStripHost
            @options={{(array)}}
            @resolveValues={{resolveValues}}
            @value={{array 99 100}}
          />
        </template>
      );
      try {
        await waitFor(".d-select__trigger");
        const opening = click(".d-select__trigger");
        await waitFor(".d-select__panel .d-select__chips .d-skeleton");
        assert
          .dom(".d-select__panel .d-select__chip")
          .exists({ count: 2 }, "one skeleton per held value");
        assert
          .dom(".d-select__panel .d-select__chip-remove")
          .doesNotExist("pending labels cannot be removed");
        resolve([]);
        await rendering;
        await opening;
        await settled();
        assert
          .dom(".d-select__panel .d-select__chips .d-select__unresolved")
          .exists({ count: 2 }, "missing values get fallback labels");
        findAll(".d-select__panel .d-select__chip-remove")[1].focus();
        await triggerKeyEvent(document.activeElement, "keydown", "Delete");
        assert
          .dom(".d-select__panel .d-select__chip-remove")
          .exists({ count: 1 }, "unresolved values can be removed");
        assert
          .dom(document.activeElement.closest("li"))
          .hasAttribute(
            "data-value",
            "99",
            "focus stays on the remaining unresolved item"
          );
      } finally {
        resolve([]);
        await rendering;
      }
    });
  }
);

/** An element's accessible name from aria-labelledby, aria-label or its text. */
function nameOf(element) {
  const ids = element?.getAttribute("aria-labelledby");
  if (ids) {
    return ids
      .split(/\s+/)
      .map((id) => document.getElementById(id)?.textContent.trim() ?? "")
      .join(" ")
      .trim();
  }
  return (
    element?.getAttribute("aria-label") ??
    element?.textContent ??
    ""
  ).trim();
}

/** The text of every element an element's aria-describedby points at. */
function descriptionOf(element) {
  return (element?.getAttribute("aria-describedby") ?? "")
    .split(/\s+/)
    .filter(Boolean)
    .map((id) => document.getElementById(id)?.textContent.trim() ?? "")
    .join(" ");
}

const serverLoad = () => ITEMS;
const serverResolve = (values) =>
  ITEMS.filter((item) => values.includes(item.id));

/** A controlled multi host for compact and overflow tests. */
class CompactHost extends Component {
  @tracked value = this.args.value ?? [];

  get items() {
    return this.args.server ? undefined : ITEMS;
  }

  get load() {
    return this.args.server ? serverLoad : undefined;
  }

  get resolveValues() {
    return this.args.server ? serverResolve : undefined;
  }

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @load={{this.load}}
      @maxVisibleChips={{@maxVisibleChips}}
      @multiple={{true}}
      @onChange={{this.onChange}}
      @options={{this.items}}
      @resolveValues={{this.resolveValues}}
      @texts={{hash ariaLabel="Fruit"}}
      @value={{this.value}}
      @variant={{@variant}}
    />
  </template>
}

const TRIGGER = ".d-select__trigger";

module(
  "Integration | ui-kit | select | DSelect (display-only chips)",
  function (hooks) {
    setupRenderingTest(hooks);

    for (const variant of ["button", "static"]) {
      test(`a ${variant} trigger's chips are display-only and readable`, async function (assert) {
        await render(
          <template>
            <CompactHost @value={{array 1 2}} @variant={{variant}} />
          </template>
        );

        assert.dom(`${TRIGGER} .d-select__chip`).exists({ count: 2 });
        assert
          .dom(`${TRIGGER} button.d-select__chip-remove`)
          .doesNotExist("no remove buttons nested in the trigger");
        const described = descriptionOf(find(".d-select"));
        assert.true(
          described.includes("Apple"),
          `describes Apple: ${described}`
        );
        assert.true(described.includes("Banana"), "and Banana");
      });
    }

    test("a mobile trigger's chips are display-only", async function (assert) {
      forceMobile();
      await render(<template><CompactHost @value={{array 1 2}} /></template>);

      assert.dom(`${TRIGGER} .d-select__chip`).exists({ count: 2 });
      assert.dom(`${TRIGGER} button.d-select__chip-remove`).doesNotExist();
    });

    test("a desktop typeahead without a cap keeps removable chips", async function (assert) {
      await render(<template><CompactHost @value={{array 1 2}} /></template>);

      assert
        .dom(`${TRIGGER} button.d-select__chip-remove`)
        .exists({ count: 2 }, "nothing changes without @maxVisibleChips");
    });

    test("a server-backed button panel lists held items in the field", async function (assert) {
      await render(
        <template>
          <CompactHost
            @server={{true}}
            @value={{array 1 2}}
            @variant="button"
          />
        </template>
      );
      await click(TRIGGER);

      assert
        .dom(".d-select__panel .d-select__chip-remove")
        .exists({ count: 2 });
    });

    test("a local button list needs no strip", async function (assert) {
      await render(
        <template>
          <CompactHost @value={{array 1 2}} @variant="button" />
        </template>
      );
      await click(TRIGGER);

      assert
        .dom(".d-select__panel .d-select__chip")
        .doesNotExist("the panel does not repeat the held items");
      assert
        .dom("[role='option'][aria-selected='true']")
        .exists({ count: 2 }, "the selected rows show them");
    });

    test("picking the first item shows a field chip without reopening", async function (assert) {
      await render(
        <template><CompactHost @server={{true}} @variant="button" /></template>
      );
      await click(TRIGGER);
      assert.dom(".d-select__panel .d-select__chip").doesNotExist();

      await click(optionWithText("Apple"));
      assert
        .dom(".d-select__panel .d-select__chip-remove")
        .exists({ count: 1 });
    });
  }
);

/** A batch resolver that answers after `ms`, honours its abort signal, and counts its calls. */
function delayedResolver(ms) {
  const calls = [];
  const resolveValues = (values, { signal } = {}) => {
    calls.push(values);
    return new Promise((resolve, reject) => {
      const timer = setTimeout(
        () => resolve(ITEMS.filter((item) => values.includes(item.id))),
        ms
      );
      signal?.addEventListener("abort", () => {
        clearTimeout(timer);
        reject(signal.reason);
      });
    });
  };
  return { calls, resolveValues };
}

const wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

/** A controlled server-backed multi whose held ids resolve through `@resolver`. */
class ResolvingHost extends Component {
  @tracked value = this.args.value ?? [];

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @load={{serverLoad}}
      @maxVisibleChips={{@maxVisibleChips}}
      @multiple={{true}}
      @onChange={{this.onChange}}
      @resolveValues={{@resolver.resolveValues}}
      @texts={{hash ariaLabel="Fruit"}}
      @value={{this.value}}
      @variant={{@variant}}
    />
  </template>
}

/** A controlled multi host exposing `@hideSelected`, `:listHeader` and the footer state. */
class PanelBlocksHost extends Component {
  @tracked value = this.args.value ?? [];

  get load() {
    return this.args.load ?? (this.args.server ? serverLoad : undefined);
  }

  get resolveValues() {
    return this.args.load || this.args.server ? serverResolve : undefined;
  }

  get items() {
    return this.args.load || this.args.server ? undefined : ITEMS;
  }

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @debounce={{@debounce}}
      @hideSelected={{@hideSelected}}
      @load={{this.load}}
      @multiple={{true}}
      @onChange={{this.onChange}}
      @options={{this.items}}
      @resolveValues={{this.resolveValues}}
      @texts={{hash ariaLabel="Fruit"}}
      @value={{this.value}}
      @variant={{@variant}}
    >
      <:listHeader as |state|>
        <span class="test-list-header">
          <span class="test-query">{{state.query}}</span>
          <span class="test-pending">{{if state.pending "yes" "no"}}</span>
          <span class="test-skeleton">
            {{~if state.showingSkeleton "yes" "no"~}}
          </span>
        </span>
      </:listHeader>
      <:footer as |state|>
        <span class="test-footer">query:{{state.query}}
          close:{{if state.close "yes" "no"~}}
        </span>
      </:footer>
    </DSelect>
  </template>
}

/** The names of the result rows currently rendered. */
const optionNames = () =>
  findAll("[role='option']").map((option) => option.textContent.trim());

module(
  "Integration | ui-kit | select | DSelect (hideSelected and listHeader)",
  function (hooks) {
    setupRenderingTest(hooks);

    test("hide selected: a button popup lists held items only as field chips", async function (assert) {
      await render(
        <template>
          <PanelBlocksHost
            @hideSelected={{true}}
            @value={{array 1}}
            @variant="button"
          />
        </template>
      );
      await click(TRIGGER);

      assert.false(optionNames().includes("Apple"), "the held row is omitted");
      assert.true(optionNames().includes("Banana"), "other rows remain");
      assert
        .dom(
          ".d-select__panel .d-select__chips .d-select__chip[data-name='Apple']"
        )
        .exists("the held item is a chip in the field");
      assert
        .dom("[role='option'] .d-select__option-selected-icon")
        .doesNotExist("rows drop the marker that could only read unselected");

      await click(".d-select__panel .d-select__chip-remove");
      assert.true(
        optionNames().includes("Apple"),
        "removing the chip brings its row back"
      );
    });

    test("hide selected: a desktop typeahead keeps held items as trigger chips only", async function (assert) {
      await render(
        <template>
          <PanelBlocksHost @hideSelected={{true}} @value={{array 1}} />
        </template>
      );
      await click(".d-select__input");

      assert.false(optionNames().includes("Apple"), "the held row is omitted");
      assert
        .dom(`${TRIGGER} .d-select__chip[data-name='Apple']`)
        .exists("the held item stays a trigger chip");
    });

    test("hide selected: the mobile modal lists held items only as field chips", async function (assert) {
      forceMobile();
      await render(
        <template>
          <PanelBlocksHost @hideSelected={{true}} @value={{array 1}} />
        </template>
      );
      await click(".d-select");

      assert.false(optionNames().includes("Apple"), "the held row is omitted");
      assert
        .dom(".d-modal .d-select__chips .d-select__chip[data-name='Apple']")
        .exists("the held item is a chip in the modal's field");
    });

    test("hide selected: a local static list shows its strip so held items stay reachable", async function (assert) {
      await render(
        <template>
          <PanelBlocksHost
            @hideSelected={{true}}
            @value={{array 1}}
            @variant="static"
          />
        </template>
      );
      await click(TRIGGER);

      assert.false(optionNames().includes("Apple"), "the held row is omitted");
      assert
        .dom(".d-select__panel .d-select__strip")
        .exists("the strip lists the held item instead")
        .includesText("Apple");
    });

    test("list header: state separates a pending search from a showing skeleton", async function (assert) {
      let release;
      let holding = false;
      const pending = [];
      const load = (filter) => {
        const answer = () =>
          ITEMS.filter((item) =>
            item.name.toLowerCase().includes((filter ?? "").toLowerCase())
          );
        return holding
          ? new Promise((resolve) => pending.push(() => resolve(answer())))
          : Promise.resolve(answer());
      };
      release = () => {
        holding = false;
        pending.splice(0).forEach((fn) => fn());
      };
      await render(
        <template>
          <PanelBlocksHost
            @debounce={{false}}
            @load={{load}}
            @value={{array 1}}
            @variant="button"
          />
        </template>
      );
      await click(TRIGGER);
      const search = find(".d-select__panel input[type='search']");
      assert.dom(".test-pending").hasText("no", "nothing is in flight at rest");

      holding = true;
      try {
        const frames = recordHeaderFrames();
        fillIn(search, "an");
        await waitUntil(
          () => find(".test-skeleton")?.textContent.trim() === "yes",
          { timeout: 2000 }
        );
        assert.deepEqual(
          frames.stop(),
          ["|yes|no", "|yes|yes"],
          "a search is pending at once with the previous results still answering the empty search; the skeleton replaces them later, and query keeps naming the last search that finished"
        );
      } finally {
        release();
      }
      await settled();
      assert.dom(".test-pending").hasText("no");
      assert.dom(".test-skeleton").hasText("no");
      assert
        .dom(".test-query")
        .hasText("an", "the new results answer the new search");
    });

    test("list header: renders between the field and the results with the answered query", async function (assert) {
      await render(
        <template>
          <PanelBlocksHost
            @server={{true}}
            @value={{array 1}}
            @variant="button"
          />
        </template>
      );
      await click(TRIGGER);

      const header = find(".d-select__panel .d-select__list-header");
      assert.dom(header).exists("the header renders in the panel");
      assert.deepEqual(
        findAll(
          ".d-select__panel .d-select__list-header, .d-select__panel [role='listbox']"
        ).map((element) =>
          element.matches(".d-select__list-header") ? "header" : "results"
        ),
        ["header", "results"],
        "the header comes before the results"
      );
      assert.strictEqual(
        header.closest("[role='listbox']"),
        null,
        "the header sits outside the listbox"
      );
      assert.dom(".test-query").hasText("", "the rows answer the empty search");

      await fillIn(".d-select__panel input[type='search']", "an");
      assert
        .dom(".test-query")
        .hasText("an", "the header reports the query its results answer");
      assert
        .dom(".d-select__panel .test-footer")
        .includesText("query:an", "the footer state carries the same query")
        .includesText("close:yes", "and DSelect's footer can still close");
    });
  }
);

module(
  "Integration | ui-kit | select | DSelect (held-label resolution)",
  function (hooks) {
    setupRenderingTest(hooks);

    for (const surface of ["mobile", "button"]) {
      test(`held-label resolution: a ${surface} trigger resolves its held ids once`, async function (assert) {
        if (surface === "mobile") {
          forceMobile();
        }
        const resolver = delayedResolver(30);
        const variant = surface === "button" ? "button" : undefined;

        await render(
          <template>
            <ResolvingHost
              @resolver={{resolver}}
              @value={{array 1 2 999}}
              @variant={{variant}}
            />
          </template>
        );
        await wait(150);
        await settled();

        assert.deepEqual(
          findAll(`${TRIGGER} .d-select__chip`).map((chip) =>
            chip.textContent.trim()
          ),
          ["Apple", "Banana", "Unknown item (999)"],
          "real ids show their items; only the missing id falls back"
        );
        assert.strictEqual(
          resolver.calls.length,
          1,
          `@resolveValues is called once: ${JSON.stringify(resolver.calls)}`
        );
        const described = descriptionOf(find(".d-select"));
        for (const label of ["Apple", "Banana", "Unknown item (999)"]) {
          assert.true(
            described.includes(label),
            `the description names ${label}: ${described}`
          );
        }
      });
    }

    test("held-label resolution: a capped trigger describes every held item from one call", async function (assert) {
      const resolver = delayedResolver(30);

      await render(
        <template>
          <ResolvingHost
            @maxVisibleChips={{1}}
            @resolver={{resolver}}
            @value={{array 1 2 3}}
            @variant="button"
          />
        </template>
      );
      await wait(150);
      await settled();

      assert.dom(`${TRIGGER} .d-select__chip`).exists({ count: 1 });
      const described = descriptionOf(find(".d-select"));
      for (const label of ["Apple", "Banana", "Cherry pie"]) {
        assert.true(
          described.includes(label),
          `the description names ${label} past the cap: ${described}`
        );
      }
      assert.strictEqual(resolver.calls.length, 1, "one call");
    });

    test("held-label resolution: opening the panel while chips resolve adds no request", async function (assert) {
      const resolver = delayedResolver(200);

      const rendering = render(
        <template>
          <ResolvingHost
            @resolver={{resolver}}
            @value={{array 1 2}}
            @variant="button"
          />
        </template>
      );
      await waitFor(TRIGGER);
      const opening = click(TRIGGER);
      await waitFor(".d-select__panel .d-select__chips");
      await Promise.all([rendering, opening]);
      await wait(300);
      await settled();

      assert.strictEqual(
        resolver.calls.length,
        1,
        `one request for the chips, description and panel: ${JSON.stringify(resolver.calls)}`
      );
      assert
        .dom(".d-select__panel .d-select__chip-remove")
        .exists({ count: 2 });
      assert.deepEqual(
        findAll(`${TRIGGER} .d-select__chip`).map((chip) =>
          chip.textContent.trim()
        ),
        ["Apple", "Banana"],
        "the trigger chips resolve to the real items"
      );
    });
  }
);

module(
  "Integration | ui-kit | select | DSelect (panel field)",
  function (hooks) {
    setupRenderingTest(hooks);

    const PANEL = ".d-select__content";
    const panelInput = () =>
      find(`${PANEL} .d-select__chips input[type="search"]`);
    const panelChips = () =>
      findAll(`${PANEL} .d-select__chips .d-select__chip`);
    const panelChipButtons = () =>
      findAll(`${PANEL} .d-select__chips .d-select__chip-remove`);

    test("panel field: a button popup holds its chips in the focused search field", async function (assert) {
      const resolver = delayedResolver(0);
      await render(
        <template>
          <ResolvingHost
            @resolver={{resolver}}
            @value={{array 1 2}}
            @variant="button"
          />
        </template>
      );
      await click(TRIGGER);

      assert
        .dom(`${PANEL} .d-select__strip`)
        .doesNotExist("no strip in the popup");
      assert.deepEqual(
        panelChips().map((chip) => chip.dataset.name),
        ["Apple", "Banana"]
      );
      assert.strictEqual(
        document.activeElement,
        panelInput(),
        "opening focuses the search field"
      );
      assert
        .dom(panelInput())
        .doesNotHaveAttribute(
          "role",
          "the open panel's input is a search field"
        )
        .hasAria("autocomplete", "list");

      await triggerKeyEvent(panelInput(), "keydown", "ArrowLeft");
      assert.strictEqual(
        document.activeElement,
        panelChipButtons()[1],
        "ArrowLeft enters the chips"
      );
      await triggerKeyEvent(document.activeElement, "keydown", "Delete");
      assert.deepEqual(
        panelChips().map((chip) => chip.dataset.name),
        ["Apple"],
        "Delete removes the focused chip"
      );

      await focus(panelInput());
      await triggerKeyEvent(panelInput(), "keydown", "Backspace");
      assert.strictEqual(panelChips().length, 0, "Backspace removes the last");
      assert.dom(PANEL).exists("the popup stays open");
    });

    test("panel field: a button popup's search drives the active descendant on desktop", async function (assert) {
      const resolver = delayedResolver(0);
      await render(
        <template>
          <ResolvingHost
            @resolver={{resolver}}
            @value={{array 1}}
            @variant="button"
          />
        </template>
      );
      find(TRIGGER).dispatchEvent(
        new MouseEvent("click", { bubbles: true, cancelable: true, detail: 0 })
      );
      await settled();
      await fillIn(panelInput(), "an");
      await triggerKeyEvent(panelInput(), "keydown", "ArrowDown");

      const active = find(`${PANEL} [role='option'].--active`);
      assert.dom(active).exists("typing activates a row");
      assert.dom(panelInput()).hasAria("activedescendant", active.id);
    });

    test("panel field: a button popup opened by a touch screen reader drives no active descendant", async function (assert) {
      sinon.stub(capabilities, "isIOS").value(true);
      const resolver = delayedResolver(0);
      await render(
        <template>
          <ResolvingHost
            @resolver={{resolver}}
            @value={{array 1}}
            @variant="button"
          />
        </template>
      );
      find(TRIGGER).dispatchEvent(
        new MouseEvent("click", { bubbles: true, cancelable: true, detail: 0 })
      );
      await settled();
      await fillIn(panelInput(), "an");
      await triggerKeyEvent(panelInput(), "keydown", "ArrowDown");

      assert.dom(`${PANEL} [role='option']`).exists("results render");
      assert
        .dom(panelInput())
        .doesNotHaveAria("activedescendant", "the reader walks the results");
    });

    for (const variant of ["button", "static"]) {
      test(`panel field: an open ${variant} trigger shows a count in place of its chips`, async function (assert) {
        await render(
          <template>
            <div style="width: 8em">
              <FrameHost
                @multiple={{true}}
                @panelChips={{true}}
                @value={{array 1 2}}
                @variant={{variant}}
              />
            </div>
          </template>
        );
        const trigger = find(TRIGGER);
        assert
          .dom(TRIGGER)
          .hasAttribute(
            "data-selection-removal",
            variant === "static" ? "strip" : "panel-chips",
            "an opted-in panel removes held items from its own list"
          );
        const chipRows = new Set(
          findAll(`${TRIGGER} .d-select__chip`).map((chip) => chip.offsetTop)
        );
        assert.true(chipRows.size > 1, "the closed chips wrap onto more rows");
        const closedHeight = trigger.offsetHeight;

        await click(TRIGGER);
        assert.dom(PANEL).exists("the popup is open");
        assert.true(
          findAll(`${TRIGGER} .d-select__chip`).every(
            (chip) => !chip.checkVisibility({ visibilityProperty: true })
          ),
          "held items are not repeated above the popup"
        );
        assert
          .dom(TRIGGER)
          .includesText(
            i18n("d_select.selected_count", { count: 2 }),
            "the trigger states how many are held"
          );
        const openHeight = trigger.offsetHeight;
        assert.true(
          openHeight < closedHeight,
          "the open trigger is one line, not the height of the chips it hides"
        );

        await click(optionWithText("Cherry pie"));
        assert
          .dom(TRIGGER)
          .includesText(
            i18n("d_select.selected_count", { count: 3 }),
            "the count follows picks made while open"
          );
        assert.strictEqual(
          trigger.offsetHeight,
          openHeight,
          "picking more while open does not grow the trigger, so the popup does not move"
        );

        await triggerKeyEvent(document.activeElement, "keydown", "Escape");
        assert.dom(PANEL).doesNotExist();
        const chips = findAll(`${TRIGGER} .d-select__chip`);
        assert.strictEqual(chips.length, 3, "closing brings the chips back");
        assert.true(
          chips.every((chip) =>
            chip.checkVisibility({ visibilityProperty: true })
          ),
          "all of them visible"
        );
        assert
          .dom(TRIGGER)
          .doesNotIncludeText(
            i18n("d_select.selected_count", { count: 3 }),
            "and drops the count"
          );
      });
    }

    for (const variant of ["button", "static"]) {
      test(`panel chips: a local ${variant} popup lists held items only as selected rows`, async function (assert) {
        await render(
          <template>
            <FrameHost
              @multiple={{true}}
              @value={{array 1 2}}
              @variant={{variant}}
            />
          </template>
        );
        await click(TRIGGER);
        assert.dom(PANEL).exists("the popup is open");
        assert
          .dom(`${PANEL} .d-select__chip`)
          .doesNotExist("the panel does not repeat the held items");
        assert
          .dom(`${PANEL} [role='option'][aria-selected='true']`)
          .exists({ count: 2 }, "the rows show what is held");
        assert
          .dom(TRIGGER)
          .hasAttribute(
            "data-selection-removal",
            "selected-rows",
            "held items are removed by toggling their rows"
          );
        assert.true(
          findAll(`${TRIGGER} .d-select__chip`).every((chip) =>
            chip.checkVisibility({ visibilityProperty: true })
          ),
          "the trigger keeps showing its chips"
        );
        assert
          .dom(TRIGGER)
          .doesNotIncludeText(
            i18n("d_select.selected_count", { count: 2 }),
            "so it needs no count"
          );
      });
    }

    test("panel chips: Backspace in a plain search field leaves the selection alone", async function (assert) {
      await render(
        <template>
          <FrameHost
            @multiple={{true}}
            @value={{array 1 2}}
            @variant="button"
          />
        </template>
      );
      await click(TRIGGER);
      const search = find(`${PANEL} input[type='search']`);
      await triggerKeyEvent(search, "keydown", "Backspace");
      assert
        .dom(`${PANEL} [role='option'][aria-selected='true']`)
        .exists({ count: 2 }, "no held item is removed out of sight");
    });

    test("panel chips: @panelChips opts a local popup into field chips", async function (assert) {
      await render(
        <template>
          <FrameHost
            @multiple={{true}}
            @panelChips={{true}}
            @value={{array 1 2}}
            @variant="button"
          />
        </template>
      );
      await click(TRIGGER);
      assert
        .dom(`${PANEL} .d-select__chip`)
        .exists({ count: 2 }, "the search field carries the held items");
      assert.dom(TRIGGER).hasAttribute("data-selection-removal", "panel-chips");
    });

    test("panel field: an open desktop typeahead keeps its chips in the trigger", async function (assert) {
      await render(
        <template>
          <FrameHost @multiple={{true}} @value={{array 1 2}} />
        </template>
      );
      await click(".d-select__input");
      assert.dom("[role='listbox']").exists("the list is open");
      assert
        .dom(`${TRIGGER} .d-select__chip`)
        .exists({ count: 2 }, "the typeahead's chips are its field");
    });

    test("panel field: Escape still closes the button popup", async function (assert) {
      const resolver = delayedResolver(0);
      await render(
        <template>
          <ResolvingHost
            @resolver={{resolver}}
            @value={{array 1}}
            @variant="button"
          />
        </template>
      );
      await click(TRIGGER);

      await triggerKeyEvent(panelInput(), "keydown", "Escape");

      assert.dom(PANEL).doesNotExist("Escape closes the popup");
    });

    test("panel field: the mobile modal holds its chips in the search field", async function (assert) {
      forceMobile();
      const resolver = delayedResolver(0);
      await render(
        <template>
          <ResolvingHost @resolver={{resolver}} @value={{array 1 2}} />
        </template>
      );
      await click(".d-select");

      const field = ".d-modal .d-select__chips";
      assert
        .dom(".d-modal .d-select__strip")
        .doesNotExist("no strip in the modal");
      assert.deepEqual(
        findAll(`${field} .d-select__chip`).map((chip) => chip.dataset.name),
        ["Apple", "Banana"]
      );
      assert
        .dom(`${field} input[type="search"]`)
        .exists("the modal's input is a search field beside the chips")
        .doesNotHaveAttribute("role");
    });

    test("panel field: a single button popup clears its value with Backspace", async function (assert) {
      await render(
        <template><FrameHost @value={{1}} @variant="button" /></template>
      );
      assert.dom(TRIGGER).includesText("Apple", "the value shows at rest");
      await click(TRIGGER);
      const field = find(`${PANEL} input[type="search"]`);
      assert.strictEqual(
        document.activeElement,
        field,
        "the search is focused"
      );
      assert.dom(field).doesNotHaveAttribute("role");

      await triggerKeyEvent(field, "keydown", "Backspace");
      assert
        .dom(TRIGGER)
        .doesNotIncludeText("Apple", "Backspace clears the single value");
    });
  }
);

module(
  "Integration | ui-kit | select | DSelect (compact and overflow)",
  function (hooks) {
    setupRenderingTest(hooks);

    test("compact mode shows a count and names it", async function (assert) {
      await render(
        <template>
          <CompactHost
            @maxVisibleChips={{0}}
            @value={{array 1 2}}
            @variant="button"
          />
        </template>
      );

      assert.dom(`${TRIGGER} .d-select__chip`).doesNotExist();
      assert
        .dom(".d-select__chips-more")
        .hasText("2")
        .hasAttribute("aria-hidden", "true");
      assert.strictEqual(nameOf(find(".d-select")), "Fruit, 2 selected");
    });

    test("overflow shows N chips and the rest as +K", async function (assert) {
      await render(
        <template>
          <CompactHost
            @maxVisibleChips={{1}}
            @value={{array 1 2 3}}
            @variant="button"
          />
        </template>
      );

      assert.dom(`${TRIGGER} .d-select__chip`).exists({ count: 1 });
      assert.dom(`${TRIGGER} .d-select__chip`).hasText("Apple");
      assert.dom(".d-select__chips-more").hasText("+2");
      assert.strictEqual(nameOf(find(".d-select")), "Fruit, 3 selected");
    });

    test("overflow on a local button list relies on the checked list", async function (assert) {
      await render(
        <template>
          <CompactHost
            @maxVisibleChips={{1}}
            @value={{array 1 2 3}}
            @variant="button"
          />
        </template>
      );
      await click(TRIGGER);

      assert
        .dom(".d-select__panel .d-select__chip")
        .doesNotExist("the panel adds no chips");
      assert
        .dom("[role='option'][aria-selected='true']")
        .exists(
          { count: 3 },
          "the selected rows show every held item beyond the trigger cap"
        );
    });

    test("the desktop typeahead compacts and lists held items in its panel", async function (assert) {
      await render(
        <template>
          <CompactHost @maxVisibleChips={{0}} @value={{array 1 2}} />
        </template>
      );

      assert.dom(`${TRIGGER} button.d-select__chip-remove`).doesNotExist();
      assert.strictEqual(
        nameOf(find("[role='combobox']")),
        "Fruit, 2 selected",
        "the input carries the count"
      );
      assert
        .dom(TRIGGER)
        .doesNotIncludeText(
          "Press Left arrow",
          "no hint about chips that are not there"
        );

      await click("[role='combobox']");
      assert.dom(".d-select__strip button").exists({ count: 2 });
    });

    test("ArrowLeft from the compact input reaches the strip", async function (assert) {
      await render(
        <template>
          <CompactHost @maxVisibleChips={{0}} @value={{array 1 2}} />
        </template>
      );
      await focus("[role='combobox']");
      await triggerKeyEvent("[role='combobox']", "keydown", "ArrowLeft");

      assert.dom(".d-select__strip").exists("the panel opens");
      assert.true(
        nameOf(document.activeElement).startsWith("Banana"),
        "focus lands on the last held item"
      );
    });

    test("removing from the strip updates the count", async function (assert) {
      await render(
        <template>
          <CompactHost
            @maxVisibleChips={{0}}
            @server={{true}}
            @value={{array 1 2}}
            @variant="button"
          />
        </template>
      );
      await click(TRIGGER);
      await click(findAll(".d-select__panel .d-select__chip-remove")[0]);

      assert.strictEqual(nameOf(find(".d-select")), "Fruit, 1 selected");
      assert.dom(".d-select__chips-more").hasText("1");
    });

    test("a pick scrolls the strip to its new chip", async function (assert) {
      const items = Array.from({ length: 14 }, (_, index) => ({
        id: index + 1,
        name: `A fairly long held item name ${index + 1}`,
      }));
      const held = items.slice(0, 12).map((item) => item.id);
      const picked = tracked(held);
      const onChange = (value) => (picked.value = value);
      await render(
        <template>
          <div style="width: 240px">
            <DSelect
              @maxVisibleChips={{1}}
              @multiple={{true}}
              @onChange={{onChange}}
              @options={{items}}
              @value={{picked.value}}
            />
          </div>
        </template>
      );
      await click("[role='combobox']");
      const strip = find(".d-select__strip");
      assert.true(
        strip.scrollHeight > strip.clientHeight,
        "the strip is taller than its scroll box"
      );

      await click("[role='option'][data-value='13']");

      const added = find(".d-select__strip-item[data-value='13']");
      const box = strip.getBoundingClientRect();
      const chip = added.getBoundingClientRect();
      assert.true(chip.top >= box.top - 0.5, "the new chip's top is in view");
      assert.true(
        chip.bottom <= box.bottom + 0.5,
        "the new chip's bottom is in view"
      );
    });

    test("pressing the strip itself keeps typing in the search field", async function (assert) {
      await render(
        <template>
          <CompactHost @maxVisibleChips={{0}} @value={{array 1 2}} />
        </template>
      );
      await click("[role='combobox']");
      await click(".d-select__strip");

      assert.strictEqual(
        document.activeElement,
        find("[role='combobox']"),
        "focus stays in the search field"
      );
    });

    test("a mobile trigger compacts too", async function (assert) {
      forceMobile();
      await render(
        <template>
          <CompactHost @maxVisibleChips={{0}} @value={{array 1 2}} />
        </template>
      );

      assert.dom(`${TRIGGER} .d-select__chip`).doesNotExist();
      assert.dom(".d-select__chips-more").hasText("2");
      assert.strictEqual(nameOf(find(".d-select")), "Fruit, 2 selected");
    });
  }
);

for (const drawn of [false, true]) {
  module(
    `Integration | ui-kit | select | DSelect (${drawn ? "caption text" : "@ariaLabelledBy"})`,
    function (hooks) {
      setupRenderingTest(hooks);

      hooks.beforeEach(async function () {
        this.nameOf = await loadAccessibleName();
      });

      const labelledBy = drawn ? undefined : "fruit-caption";
      const caption = drawn ? "Fruit" : undefined;

      test("a button trigger is named by the caption, then the value", async function (assert) {
        const held = tracked(null);
        await render(
          <template>
            {{#unless drawn}}<span id="fruit-caption">Fruit</span>{{/unless}}
            <DSelect
              @ariaLabelledBy={{labelledBy}}
              @options={{ITEMS}}
              @texts={{hash caption=caption}}
              @value={{held.value}}
              @variant="button"
            />
          </template>
        );

        assert.strictEqual(this.nameOf(find(".d-select")), "Fruit");
        if (drawn) {
          assert
            .dom(`${TRIGGER} .d-select__caption`)
            .hasText("Fruit", "the trigger draws its caption");
          assert
            .dom(`${TRIGGER} .d-select__placeholder`)
            .doesNotExist("the caption stands in for the placeholder");
        }
        held.value = 1;
        await settled();
        assert.strictEqual(this.nameOf(find(".d-select")), "Fruit Apple");
        assert.dom(".d-select").doesNotHaveAttribute("aria-label");
      });

      test("a static trigger is named by the caption alone, since its contents are its value", async function (assert) {
        await render(
          <template>
            {{#unless drawn}}<span id="fruit-caption">Fruit</span>{{/unless}}
            <DSelect
              @ariaLabelledBy={{labelledBy}}
              @options={{ITEMS}}
              @texts={{hash caption=caption}}
              @value={{1}}
              @variant="static"
            />
          </template>
        );

        assert.strictEqual(this.nameOf(find(".d-select")), "Fruit");
        assert.strictEqual(
          readableTextOf(find(".d-select")),
          "Apple",
          "the value is read without the caption"
        );
        assert.dom(".d-select").doesNotHaveAttribute("aria-label");
      });

      if (drawn) {
        test("a caption that doesn't name the trigger is still read", async function (assert) {
          // Debug builds refuse the combination; production builds still draw the caption.
          const originalAssert = getDebugFunction("assert");
          setDebugFunction("assert", () => {});
          try {
            await render(
              <template>
                <span id="basket-caption">Basket</span>
                <DSelect
                  @ariaLabelledBy="basket-caption"
                  @options={{ITEMS}}
                  @texts={{hash caption="Fruit"}}
                  @value={{1}}
                  @variant="static"
                />
              </template>
            );

            assert.strictEqual(this.nameOf(find(".d-select")), "Basket");
            assert.strictEqual(
              readableTextOf(find(".d-select")),
              "Fruit Apple"
            );
          } finally {
            setDebugFunction("assert", originalAssert);
          }
        });
      }

      test("a disabled static trigger is named by the caption, then the value", async function (assert) {
        await render(
          <template>
            {{#unless drawn}}<span id="fruit-caption">Fruit</span>{{/unless}}
            <DSelect
              @ariaLabelledBy={{labelledBy}}
              @disabled={{true}}
              @options={{ITEMS}}
              @texts={{hash caption=caption}}
              @value={{1}}
              @variant="static"
            />
          </template>
        );

        assert.strictEqual(this.nameOf(find(".d-select")), "Fruit Apple");
      });

      if (!drawn) {
        test("an icon-only static trigger is named by the caption, then the value", async function (assert) {
          await render(
            <template>
              <span id="fruit-caption">Fruit</span>
              <DSelect
                @ariaLabelledBy="fruit-caption"
                @icon="gear"
                @iconOnly={{true}}
                @options={{ITEMS}}
                @texts={{hash ariaLabel="Fruit"}}
                @value={{1}}
                @variant="static"
              />
            </template>
          );

          assert.dom(".d-select.--icon-only").exists();
          assert.strictEqual(this.nameOf(find(".d-select")), "Fruit Apple");
        });
      }

      test("a typeahead's input and list are named by the caption", async function (assert) {
        await render(
          <template>
            {{#unless drawn}}<span id="fruit-caption">Fruit</span>{{/unless}}
            <DSelect
              @ariaLabelledBy={{labelledBy}}
              @options={{ITEMS}}
              @texts={{hash caption=caption}}
            />
          </template>
        );
        if (drawn) {
          assert
            .dom("[role='combobox']")
            .hasAttribute("placeholder", /./, "the input keeps its prompt");
          await click(".d-select__caption");
          assert
            .dom("[role='combobox']")
            .isFocused("the caption focuses the input, as a label does");
        }
        await click("[role='combobox']");

        assert.strictEqual(this.nameOf(find("[role='combobox']")), "Fruit");
        assert.strictEqual(this.nameOf(find("[role='listbox']")), "Fruit");
        assert.dom("[role='combobox']").doesNotHaveAttribute("aria-label");
        assert.dom("[role='listbox']").doesNotHaveAttribute("aria-label");
      });

      test("a typeahead's input is named by the caption alone, since it holds the value", async function (assert) {
        await render(
          <template>
            {{#unless drawn}}<span id="fruit-caption">Fruit</span>{{/unless}}
            <DSelect
              @ariaLabelledBy={{labelledBy}}
              @options={{ITEMS}}
              @texts={{hash caption=caption}}
              @value={{1}}
            />
          </template>
        );

        assert.dom("[role='combobox']").hasValue("Apple");
        assert.strictEqual(this.nameOf(find("[role='combobox']")), "Fruit");
      });

      test("a searchable panel's field is named by the caption", async function (assert) {
        await render(
          <template>
            {{#unless drawn}}<span id="fruit-caption">Fruit</span>{{/unless}}
            <DSelect
              @ariaLabelledBy={{labelledBy}}
              @options={{ITEMS}}
              @texts={{hash caption=caption}}
              @variant="button"
            />
          </template>
        );
        await click(TRIGGER);

        assert.strictEqual(this.nameOf(find(".d-select__filter")), "Fruit");
      });

      for (const mobile of [false, true]) {
        const overlay = mobile ? ".fk-d-menu-modal" : ".fk-d-menu";

        test(`the ${mobile ? "mobile modal" : "desktop panel"} is named by the caption alone`, async function (assert) {
          if (mobile) {
            forceMobile();
          }

          await render(
            <template>
              {{#unless drawn}}<span id="fruit-caption">Fruit</span>{{/unless}}
              <DSelect
                @ariaLabelledBy={{labelledBy}}
                @options={{ITEMS}}
                @texts={{hash caption=caption}}
                @value={{1}}
                @variant="button"
              />
            </template>
          );
          await click(TRIGGER);

          assert.strictEqual(this.nameOf(find(overlay)), "Fruit");
          assert.dom(overlay).doesNotHaveAttribute("aria-label");
        });
      }

      test("a compact multiple trigger is named by the caption, then the count", async function (assert) {
        const held = tracked([]);
        await render(
          <template>
            {{#unless drawn}}<span id="fruit-caption">Fruit</span>{{/unless}}
            <DSelect
              @ariaLabelledBy={{labelledBy}}
              @maxVisibleChips={{0}}
              @multiple={{true}}
              @options={{ITEMS}}
              @texts={{hash caption=caption}}
              @value={{held.value}}
              @variant="button"
            />
          </template>
        );

        if (drawn) {
          assert
            .dom(`${TRIGGER} .d-select__placeholder`)
            .doesNotExist("the caption stands in for the placeholder");
        }
        held.value = [1, 2];
        await settled();
        assert.strictEqual(this.nameOf(find(".d-select")), "Fruit 2 selected");
        if (drawn) {
          assert
            .dom(`${TRIGGER} .d-select__caption`)
            .hasText("Fruit", "the caption stays beside the count");
          assert.dom(`${TRIGGER} .d-select__chips-more`).hasText("2");
        }
      });

      if (drawn) {
        test("a caption asserts beside @ariaLabelledBy, which would give a second name", async function (assert) {
          const errors = [];
          setupOnerror((error) => errors.push(error.message));

          await render(
            <template>
              <span id="other-caption">Other</span>
              <DSelect
                @ariaLabelledBy="other-caption"
                @options={{ITEMS}}
                @texts={{hash caption="Fruit"}}
                @variant="button"
              />
            </template>
          );
          resetOnerror();

          assert.true(
            errors.some(
              (m) => /Assertion Failed/.test(m) && /@ariaLabelledBy/.test(m)
            )
          );
        });

        test("a caption asserts on an @iconOnly trigger, which has no room for it", async function (assert) {
          const errors = [];
          setupOnerror((error) => errors.push(error.message));

          await render(
            <template>
              <DSelect
                @icon="gear"
                @iconOnly={{true}}
                @options={{ITEMS}}
                @texts={{hash ariaLabel="Fruit" caption="Fruit"}}
                @value={{1}}
                @variant="static"
              />
            </template>
          );
          resetOnerror();

          assert.true(
            errors.some(
              (m) => /Assertion Failed/.test(m) && /@iconOnly/.test(m)
            )
          );
        });
      } else {
        test("a caption id missing from the page warns", async function (assert) {
          const warn = sinon.stub(console, "warn");
          try {
            await render(
              <template>
                <DSelect @ariaLabelledBy="no-such-caption" @options={{ITEMS}} />
              </template>
            );
            assert.true(warn.calledWithMatch("no-such-caption"));
          } finally {
            warn.restore();
          }
        });
      }
    }
  );
}

function stripButton(value) {
  return find(
    `.d-select__strip-item[data-value='${value}'] .d-select__strip-remove`
  );
}

module(
  "Integration | ui-kit | select | DSelect (locked values in the strip and static root)",
  function (hooks) {
    setupRenderingTest(hooks);

    /** A controlled capped or static multi select with locked values. */
    async function renderLocked({ value, locked = [1], variant } = {}) {
      const held = tracked(value);
      const onChange = (next) => (held.value = next);
      await render(
        <template>
          <DSelect
            @lockedValues={{locked}}
            @maxVisibleChips={{if variant undefined 0}}
            @multiple={{true}}
            @onChange={{onChange}}
            @options={{ITEMS}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
            @variant={{variant}}
          />
        </template>
      );
      return held;
    }

    test("a locked strip item is focusable, shows a lock and ignores removal", async function (assert) {
      const held = await renderLocked({ value: [1, 2] });
      await focus("[role='combobox']");
      await triggerKeyEvent("[role='combobox']", "keydown", "ArrowLeft");

      assert
        .dom(".d-select__strip-item[data-value='1']")
        .hasClass("--locked", "the locked item carries the modifier");
      assert
        .dom(stripButton(1))
        .hasAttribute("aria-disabled", "true", "its button is disabled")
        .isNotDisabled("but still focusable");
      assert
        .dom(".d-select__strip-item[data-value='1'] .d-icon-lock")
        .exists("a lock replaces the remove icon");
      assert.strictEqual(
        nameOf(stripButton(1)),
        "Apple Can't be removed",
        "it is named by its label and the locked hint"
      );

      await triggerKeyEvent(stripButton(2), "keydown", "ArrowLeft");
      assert.strictEqual(
        document.activeElement,
        stripButton(1),
        "arrows reach the locked item"
      );
      for (const key of ["Enter", " ", "Backspace", "Delete"]) {
        await triggerKeyEvent(stripButton(1), "keydown", key);
        assert.deepEqual(held.value, [1, 2], `${key} removes nothing`);
        assert.strictEqual(
          document.activeElement,
          stripButton(1),
          `focus stays after ${key}`
        );
      }
      await click(stripButton(1));
      assert.deepEqual(held.value, [1, 2], "a click removes nothing");
    });

    test("Backspace on a capped field with a locked last value opens the strip at it", async function (assert) {
      const held = await renderLocked({ value: [2, 1] });
      await focus("[role='combobox']");
      await triggerKeyEvent("[role='combobox']", "keydown", "Backspace");

      assert.deepEqual(held.value, [2, 1], "nothing was removed");
      assert.strictEqual(
        document.activeElement,
        stripButton(1),
        "focus lands on the locked item"
      );
    });

    test("Backspace on a static root clears only the removable values", async function (assert) {
      const held = await renderLocked({ value: [1, 2, 3], variant: "static" });
      await focus(TRIGGER);
      await triggerKeyEvent(TRIGGER, "keydown", "Backspace");

      assert.deepEqual(held.value, [1], "the locked value stays");
    });
  }
);

/** A controlled host that draws the default trigger, with no blocks. */
class IconHost extends Component {
  @tracked value = this.args.value ?? null;

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @icon={{@icon}}
      @onChange={{this.onChange}}
      @options={{@options}}
      @value={{this.value}}
      @variant={{@variant}}
    />
  </template>
}

module(
  "Integration | ui-kit | select | DSelect trigger icons",
  function (hooks) {
    setupRenderingTest(hooks);

    const OPTIONS = [
      selectOption({ id: 1, name: "Apple" }, { icon: "far-heart" }),
      { id: 2, name: "Banana" },
    ];
    const selectionIcons = () =>
      findAll(".d-select__trigger .d-select__selection-icon");

    /** Whether `first` comes before the element whose text includes `text`. */
    const precedes = (container, first, text) =>
      container.innerHTML.indexOf(first) >= 0 &&
      container.innerHTML.indexOf(first) < container.innerHTML.indexOf(text);

    test("a static trigger draws the held resolved option's icon before its label", async function (assert) {
      await render(
        <template>
          <IconHost @options={{OPTIONS}} @value={{1}} @variant="static" />
        </template>
      );

      const value = find(".d-select__value");
      assert.dom(value).hasText("Apple");
      assert
        .dom(".d-select__selection-icon.d-icon-far-heart", value)
        .exists({ count: 1 });
      assert.true(precedes(value, "d-icon-far-heart", "Apple"), "icon first");
    });

    test("a button trigger draws the held resolved option's icon", async function (assert) {
      await render(
        <template>
          <IconHost @options={{OPTIONS}} @value={{1}} @variant="button" />
        </template>
      );

      assert.strictEqual(selectionIcons().length, 1);
      assert.dom(selectionIcons()[0]).hasClass("d-icon-far-heart");
    });

    test("a held resolved option without an icon draws none", async function (assert) {
      await render(
        <template>
          <IconHost @options={{OPTIONS}} @value={{2}} @variant="static" />
        </template>
      );

      assert.dom(".d-select__value").hasText("Banana");
      assert.strictEqual(selectionIcons().length, 0);
    });

    test("@icon always wins over the held resolved option's icon", async function (assert) {
      await render(
        <template>
          <IconHost
            @icon="gear"
            @options={{OPTIONS}}
            @value={{1}}
            @variant="static"
          />
        </template>
      );

      assert.dom(".d-select__leading-icon.d-icon-gear").exists({ count: 1 });
      assert
        .dom(".d-select__trigger .d-icon-far-heart")
        .doesNotExist("the held icon steps aside");
    });

    test("a selection block's content follows the held icon", async function (assert) {
      await render(
        <template>
          <DSelect @options={{OPTIONS}} @value={{1}} @variant="static">
            <:selection as |option|>
              <span class="custom-selection">{{option.record.name}}</span>
            </:selection>
          </DSelect>
        </template>
      );

      const value = find(".d-select__value");
      assert.dom(".custom-selection", value).hasText("Apple");
      assert.dom(".d-icon-far-heart", value).exists({ count: 1 });
      assert.true(
        precedes(value, "d-icon-far-heart", "custom-selection"),
        "the icon precedes the block"
      );
    });

    test("a pending selection shows one skeleton and no icon", async function (assert) {
      let answer;
      const resolveValues = () => new Promise((resolve) => (answer = resolve));
      const options = [];

      const rendered = render(
        <template>
          <DSelect
            @iconField="glyph"
            @options={{options}}
            @resolveValues={{resolveValues}}
            @value={{7}}
            @variant="static"
          />
        </template>
      );
      await waitFor(".d-select__trigger .d-skeleton");

      assert
        .dom(".d-select__trigger .d-skeleton")
        .exists({ count: 1 }, "one skeleton while the value resolves");
      assert.strictEqual(selectionIcons().length, 0, "no icon while pending");

      answer([{ id: 7, name: "Seven", glyph: "star" }]);
      await rendered;

      assert.dom(".d-select__trigger .d-skeleton").doesNotExist();
      assert.dom(".d-select__value").hasText("Seven");
      assert.dom(".d-select__value .d-icon-star").exists({ count: 1 });
    });

    test("an unresolved held value draws no icon", async function (assert) {
      const options = [];

      await render(
        <template>
          <DSelect
            @iconField="glyph"
            @options={{options}}
            @value={{99}}
            @variant="static"
          />
        </template>
      );

      assert.dom(".d-select__value").exists();
      assert.strictEqual(selectionIcons().length, 0);
    });

    test("a typeahead shows the held icon at rest and while focused, never while typing", async function (assert) {
      await render(
        <template>
          <IconHost @options={{OPTIONS}} @value={{1}} @variant="typeahead" />
        </template>
      );

      assert.dom("[role='combobox']").hasValue("Apple");
      assert.strictEqual(selectionIcons().length, 1, "drawn at rest");
      assert.dom(selectionIcons()[0]).hasClass("d-icon-far-heart");

      await click("[role='combobox']");
      assert.strictEqual(selectionIcons().length, 1, "drawn while focused");

      await fillIn("[role='combobox']", "ban");
      assert.strictEqual(selectionIcons().length, 0, "hidden while typing");
    });

    test("a typeahead with a selection block keeps the held icon while focused", async function (assert) {
      await render(
        <template>
          <DSelect @options={{OPTIONS}} @value={{1}} @variant="typeahead">
            <:selection as |option|>
              <span class="custom-selection">{{option.record.name}}</span>
            </:selection>
          </DSelect>
        </template>
      );

      assert.dom(".custom-selection").hasText("Apple");
      assert.strictEqual(selectionIcons().length, 1, "drawn at rest");

      await click("[role='combobox']");
      assert
        .dom(".custom-selection")
        .doesNotExist("focus hands the label to the input");
      assert.dom("[role='combobox']").hasValue("Apple");
      assert.strictEqual(
        selectionIcons().length,
        1,
        "the icon stays beside the input"
      );

      await fillIn("[role='combobox']", "ban");
      assert.strictEqual(selectionIcons().length, 0, "hidden while typing");
    });

    test("a mobile typeahead draws the held icon before its label", async function (assert) {
      forceMobile();
      await render(
        <template>
          <IconHost @options={{OPTIONS}} @value={{1}} @variant="typeahead" />
        </template>
      );

      const presentation = find(".d-select__presentation");
      assert.dom(presentation).hasText("Apple");
      assert
        .dom(".d-select__selection-icon.d-icon-far-heart", presentation)
        .exists({ count: 1 });
      assert.true(precedes(presentation, "d-icon-far-heart", "Apple"));
    });

    test("@iconOnly without @icon is ignored with a warning", async function (assert) {
      const warn = sinon.stub(console, "warn");

      try {
        await render(
          <template>
            <DSelect
              @iconOnly={{true}}
              @options={{OPTIONS}}
              @texts={{hash ariaLabel="Fruit"}}
              @value={{2}}
              @variant="static"
            />
          </template>
        );

        assert
          .dom(".d-select__trigger.--icon-only")
          .doesNotExist("the trigger keeps its text layout");
        assert.dom(".d-select__value").hasText("Banana", "the value shows");
        assert.true(
          warn.calledWithMatch("iconOnly requires an icon"),
          "a warning names what is missing"
        );
      } finally {
        warn.restore();
      }
    });
  }
);

class NoneHost extends Component {
  @tracked value = this.args.value ?? null;

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @ariaLabelledBy={{@ariaLabelledBy}}
      @identifier="test-select"
      @noneOption={{@noneOption}}
      @onChange={{this.onChange}}
      @options={{ITEMS}}
      @texts={{hash
        ariaLabel=@ariaLabel
        noneLabel="(none)"
        placeholder="Pick a fruit"
      }}
      @value={{this.value}}
      @variant={{@variant}}
    />
  </template>
}

class NoneSelectionHost extends NoneHost {
  <template>
    <DSelect
      @identifier="test-select"
      @noneOption={{true}}
      @onChange={{this.onChange}}
      @options={{ITEMS}}
      @texts={{hash noneLabel="(none)" placeholder="Pick a fruit"}}
      @value={{this.value}}
    >
      <:selection as |option|>
        <span class="held-name">{{option.label}}</span>
      </:selection>
    </DSelect>
  </template>
}

module("Integration | ui-kit | select | DSelect (none held)", function (hooks) {
  setupRenderingTest(hooks);

  test("a typeahead shows the none label while nothing is chosen", async function (assert) {
    await render(<template><NoneHost @noneOption={{true}} /></template>);

    assert.dom(".d-select__input").hasValue("(none)");
    assert
      .dom(".d-select__input")
      .doesNotHaveAttribute("placeholder", "none is a value, not a prompt");

    await click(".d-select__input");
    await click("[role='option'][data-value='2']");
    assert.dom(".d-select__input").hasValue("Banana");

    await click(".d-select__input");
    await click("[role='option'].--none");
    assert
      .dom(".d-select__input")
      .hasValue("(none)", "picking none shows it again");
  });

  test("a typeahead with a :selection block shows the none label", async function (assert) {
    await render(<template><NoneSelectionHost /></template>);

    assert.dom(".d-select__input").hasValue("(none)");
    assert
      .dom(".d-select__trigger .held-name")
      .doesNotExist("the block only draws a chosen option");
  });

  test("typing searches instead of the none label, and leaving restores it", async function (assert) {
    await render(<template><NoneHost @noneOption={{true}} /></template>);

    await fillIn(".d-select__input", "ban");
    assert.deepEqual(
      findAll("[role='option']").map((option) => option.dataset.value),
      ["2"],
      "the query is what was typed"
    );

    await triggerKeyEvent(".d-select__input", "keydown", "Escape");
    await triggerKeyEvent(".d-select__input", "keydown", "Escape");
    assert.dom(".d-select__input").hasValue("(none)");
  });

  test("a static control shows the none label as its value", async function (assert) {
    await render(
      <template>
        <NoneHost @ariaLabel="Fruit" @noneOption={{true}} @variant="static" />
      </template>
    );

    assert.dom(".d-select__trigger .d-select__value").hasText("(none)");
    assert.dom(".d-select__trigger .d-select__placeholder").doesNotExist();
  });

  test("a button control announces the none label as its value", async function (assert) {
    await render(
      <template>
        <NoneHost @ariaLabel="Fruit" @noneOption={{true}} @variant="button" />
      </template>
    );

    assert
      .dom(".d-select__trigger")
      .hasAttribute("aria-label", "Fruit, (none)");
  });

  test("a labelled static control is named by its caption and shows the none label as its value", async function (assert) {
    await render(
      <template>
        <span id="fruit-caption">Fruit</span>
        <NoneHost
          @ariaLabelledBy="fruit-caption"
          @noneOption={{true}}
          @variant="static"
        />
      </template>
    );

    const names = find(".d-select__trigger")
      .getAttribute("aria-labelledby")
      .split(" ")
      .map((id) => document.getElementById(id)?.textContent.trim());
    assert.deepEqual(names, ["Fruit"]);
    assert.dom(".d-select__trigger .d-select__value").hasText("(none)");
  });

  test("on mobile, the field shows the none label", async function (assert) {
    forceMobile();
    await render(<template><NoneHost @noneOption={{true}} /></template>);

    assert.dom(".d-select__trigger .d-select__presentation").hasText("(none)");
    assert.dom(".d-select__trigger .d-select__placeholder").doesNotExist();
  });

  test("without a none option, an empty field shows the placeholder", async function (assert) {
    await render(<template><NoneHost /></template>);

    assert.dom(".d-select__input").hasValue("");
    assert.dom(".d-select__input").hasAttribute("placeholder", "Pick a fruit");
  });
});

module("Integration | ui-kit | select | DSelect (menu item)", function (hooks) {
  setupRenderingTest(hooks);

  const renderMenuItem = () =>
    render(
      <template>
        <DSelect
          @menuItem={{true}}
          @onChange={{noop}}
          @options={{ITEMS}}
          @value={{1}}
          @variant="static"
        />
      </template>
    );

  test("a menu item opens its list beside the row with the arrow pointing at it", async function (assert) {
    await renderMenuItem();

    assert
      .dom(".d-select__trigger.--menu-item .d-select__caret.d-icon-angle-right")
      .exists("the caret points at the side the list opens on");

    await focus(TRIGGER);
    await triggerKeyEvent(TRIGGER, "keydown", "ArrowDown");

    assert
      .dSelect(".d-select")
      .isClosed("Down is left to the menu instead of opening the list");

    await triggerKeyEvent(TRIGGER, "keydown", "ArrowRight");

    assert.dSelect(".d-select").isOpen("the arrow toward the list opens it");
    assert
      .dom("[data-placement]")
      .hasAttribute(
        "data-placement",
        "right-start",
        "the list opens beside the row"
      );
  });

  test("a right-to-left menu item opens its list to the left", async function (assert) {
    // The page's direction: the keys read the trigger's own, the placement the root's class.
    const root = document.documentElement;
    root.classList.add("rtl");

    try {
      await render(
        <template>
          <div dir="rtl">
            <DSelect
              @menuItem={{true}}
              @onChange={{noop}}
              @options={{ITEMS}}
              @value={{1}}
              @variant="static"
            />
          </div>
        </template>
      );
      await focus(TRIGGER);
      await triggerKeyEvent(TRIGGER, "keydown", "ArrowRight");

      assert
        .dSelect(".d-select")
        .isClosed("the arrow pointing away from the list leaves it closed");

      await triggerKeyEvent(TRIGGER, "keydown", "ArrowLeft");

      assert.dSelect(".d-select").isOpen("the arrow toward the list opens it");
      assert
        .dom("[data-placement]")
        .hasAttribute(
          "data-placement",
          "left-start",
          "the list opens on the left"
        );

      await triggerKeyEvent(TRIGGER, "keydown", "ArrowRight");

      assert
        .dSelect(".d-select")
        .isClosed("the arrow back toward the row closes it");
    } finally {
      root.classList.remove("rtl");
    }
  });

  test("Up and Down wrap around a menu item's list", async function (assert) {
    await renderMenuItem();
    await focus(TRIGGER);
    await triggerKeyEvent(TRIGGER, "keydown", "ArrowRight");

    assert
      .dom(".d-select__option.--active[data-value='1']")
      .exists("the list opens on the held option");

    await triggerKeyEvent(TRIGGER, "keydown", "ArrowUp");

    assert
      .dom(".d-select__option.--active[data-value='3']")
      .exists("Up from the first option moves to the last");

    await triggerKeyEvent(TRIGGER, "keydown", "ArrowDown");

    assert
      .dom(".d-select__option.--active[data-value='1']")
      .exists("Down from the last option moves to the first");
  });

  test("the arrow back toward the row closes a menu item's list", async function (assert) {
    await renderMenuItem();
    await focus(TRIGGER);
    await triggerKeyEvent(TRIGGER, "keydown", "ArrowRight");

    assert.dSelect(".d-select").isOpen("the list is open");

    await triggerKeyEvent(TRIGGER, "keydown", "ArrowLeft");

    assert.dSelect(".d-select").isClosed("Left closes the list");
    assert.dom(TRIGGER).isFocused("focus stays on the row");
  });
});

module(
  "Integration | ui-kit | select | DSelect (opens on insert)",
  function (hooks) {
    setupRenderingTest(hooks);

    const FOCUSED = {
      typeahead: ".d-select__input",
      button: ".d-select__panel .d-select__input",
      static: ".d-select__trigger",
    };

    for (const [variant, focused] of Object.entries(FOCUSED)) {
      test(`${variant}: opens once, with the focus ready to pick`, async function (assert) {
        const state = trackedObject({ value: null, openOn: "insert" });

        await render(
          <template>
            <DSelect
              @openOn={{state.openOn}}
              @options={{ITEMS}}
              @value={{state.value}}
              @variant={{variant}}
            />
          </template>
        );

        assert.dSelect(".d-select").isOpen();
        assert.dom(focused).isFocused();

        await triggerKeyEvent(document.activeElement, "keydown", "Escape");

        assert.dSelect(".d-select").isClosed();

        state.value = 1;
        state.openOn = undefined;
        await settled();
        state.openOn = "insert";
        await settled();

        assert
          .dSelect(".d-select")
          .isClosed("a later change doesn't reopen it");
      });
    }

    test("a locked select stays closed", async function (assert) {
      await render(
        <template>
          <DSelect
            class="--off"
            @disabled={{true}}
            @openOn="insert"
            @options={{ITEMS}}
          />
          <DSelect
            class="--fixed"
            @openOn="insert"
            @options={{ITEMS}}
            @readonly={{true}}
            @value={{1}}
          />
        </template>
      );

      assert.dSelect(".--off").isClosed();
      assert.dSelect(".--fixed").isClosed();
      assert.dom(".--fixed .d-select__input").isNotFocused();
    });

    test("takes the focus from the dialog it appears in", async function (assert) {
      await render(
        <template>
          <DModal @closeModal={{noop}} @inline={{true}} @title="Assign">
            <:body>
              <input class="first-field" />
              <DSelect @openOn="insert" @options={{ITEMS}} />
            </:body>
          </DModal>
        </template>
      );

      assert.dSelect(".d-select").isOpen();
      assert.dom(".d-select__input").isFocused();
    });

    test("opens as a sheet on mobile", async function (assert) {
      forceMobile();

      await render(
        <template><DSelect @openOn="insert" @options={{ITEMS}} /></template>
      );

      assert.dom(".d-modal.fk-d-menu-modal [role='listbox']").exists();
      assert.dom(".fk-d-menu-modal .d-select__input").isFocused();
    });
  }
);
