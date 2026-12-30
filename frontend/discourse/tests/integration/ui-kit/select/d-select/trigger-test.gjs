import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { getDebugFunction, setDebugFunction } from "@ember/debug";
import { action } from "@ember/object";
import { getOwner } from "@ember/owner";
import { trackedObject } from "@ember/reactive/collections";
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
import loadAccessibleName from "discourse/lib/load-accessible-name";
import { forceMobile } from "discourse/lib/mobile";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import {
  Host,
  ITEMS,
} from "discourse/tests/helpers/ui-kit/select/d-select-hosts";
import { controlledEngine } from "discourse/tests/helpers/ui-kit/select/select-extension-helpers";
import DModal from "discourse/ui-kit/d-modal";
import SelectOptionContent from "discourse/ui-kit/select/-internals/parts/select-option-content";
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
module(
  "Integration | ui-kit | select | DSelect | @markerIcon",
  function (hooks) {
    setupRenderingTest(hooks);

    test("a single-select renders @markerIcon on the selected option", async function (assert) {
      await render(
        <template>
          <DSelect @markerIcon="star" @options={{ITEMS}} @value={{1}} />
        </template>
      );
      await click("[role='combobox']");

      assert
        .dom(
          "[role='option'][aria-selected='true'] .d-select__option-marker.d-icon-star"
        )
        .exists("the selected row carries the custom icon in single-select");
    });

    test("a single-select has no marker unless it is given an icon", async function (assert) {
      const icon = tracked(null);

      await render(
        <template>
          <DSelect @markerIcon={{icon.value}} @options={{ITEMS}} @value={{1}} />
        </template>
      );
      await click("[role='combobox']");

      assert
        .dom("[role='option'] .d-select__option-marker")
        .doesNotExist("the held option is shown by aria-selected alone");

      icon.value = "check";
      await settled();

      assert
        .dom(
          "[role='option'][aria-selected='true'] .d-select__option-marker.d-icon-check"
        )
        .hasStyle({ visibility: "visible" }, "the held row shows the check");
      assert
        .dom("[role='option'][aria-selected='false'] .d-select__option-marker")
        .hasStyle(
          { visibility: "hidden" },
          "the other rows only keep room for it"
        );
    });

    test("a single-select that holds nothing leaves no room for the check", async function (assert) {
      const value = tracked(null);

      await render(
        <template>
          <DSelect
            @markerIcon="check"
            @options={{ITEMS}}
            @value={{value.value}}
          />
        </template>
      );
      await click("[role='combobox']");

      assert
        .dom("[role='option'] .d-select__option-marker")
        .doesNotExist("there is nothing to mark");

      value.value = 1;
      await settled();

      assert
        .dom("[role='option'][aria-selected='true'] .d-icon-check")
        .exists("a value set while the list is open is marked");
    });

    test("a single-select marks the none option while it is what the select holds", async function (assert) {
      await render(
        <template>
          <DSelect
            @markerIcon="check"
            @noneOption={{true}}
            @options={{ITEMS}}
          />
        </template>
      );
      await click("[role='combobox']");

      assert
        .dom("[role='option'].--none .d-icon-check")
        .hasStyle({ visibility: "visible" });
    });

    test("@markerIcon={{false}} asserts on a multi-select", async function (assert) {
      const messages = [];
      setupOnerror((error) => messages.push(error.message));

      await render(
        <template>
          <DSelect
            @markerIcon={{false}}
            @multiple={{true}}
            @options={{ITEMS}}
          />
        </template>
      );
      await click("[role='combobox']");

      assert.true(
        messages.some((message) => message.includes("markerIcon")),
        `the assertion names markerIcon: ${messages}`
      );
    });
  }
);
module(
  "Integration | ui-kit | select | DSelect | @showCaret",
  function (hooks) {
    setupRenderingTest(hooks);

    test("the caret shows by default and @showCaret={{false}} suppresses it", async function (assert) {
      for (const { name, showCaret, shown } of [
        { name: "without @showCaret", showCaret: undefined, shown: true },
        { name: "@showCaret={{false}}", showCaret: false, shown: false },
      ]) {
        await render(
          <template>
            <DSelect @options={{ITEMS}} @showCaret={{showCaret}} />
          </template>
        );

        if (shown) {
          assert.dom(".d-select__caret").exists(`${name}: the caret shows`);
        } else {
          assert
            .dom(".d-select__caret")
            .doesNotExist(`${name}: the caret is hidden`);
        }
      }
    });
  }
);
module(
  "Integration | ui-kit | select | DSelect | frame args",
  function (hooks) {
    setupRenderingTest(hooks);

    // On the button and static variants the clear button is the first labelable descendant, so an
    // enclosing label would forward its clicks to it.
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
    // field the behaviour a label normally provides. A label focuses a text field or a native
    // select without opening anything. The static variant has no inner input, so the controller
    // is the trigger.
    test("a surrounding label focuses a typeahead or static controller without opening the panel", async function (assert) {
      for (const { variant, focused } of [
        { variant: undefined, focused: ".d-select__input" },
        { variant: "static", focused: ".d-select__trigger" },
      ]) {
        const name = variant ?? "typeahead";
        await render(
          <template>
            <label class="field-label">
              <span class="field-text">Choice</span>
              <FrameHost @value={{1}} @variant={{variant}} />
            </label>
          </template>
        );

        await click(".field-text");
        assert.strictEqual(
          document.activeElement,
          find(focused),
          `${name}: the controller takes focus`
        );
        assert
          .dom("[role='listbox']")
          .doesNotExist(
            `${name}: clicking the caption does not open the panel`
          );
      }
    });

    // On a phone the static trigger opens a modal and keeps no inner controller, so only its
    // role tells it apart from a button trigger here.
    test("on a phone, a surrounding label focuses a static trigger without opening the modal", async function (assert) {
      forceMobile();
      await render(
        <template>
          <label class="field-label">
            <span class="field-text">Choice</span>
            <FrameHost @value={{1}} @variant="static" />
          </label>
        </template>
      );

      await click(".field-text");
      assert.dom(".d-select__trigger").isFocused("the trigger takes focus");
      assert
        .dom("[role='listbox']")
        .doesNotExist("clicking the caption does not open the modal");
    });

    // A label activates a native button, so it opens a button trigger. VoiceOver in Safari presses
    // a button by clicking the first form control inside it, which is the sink, so that press
    // must open the panel too.
    test("a surrounding label or a press on the sink opens a button trigger", async function (assert) {
      for (const { name, press } of [
        { name: "the caption", press: () => click(".field-text") },
        {
          name: "a press on the sink",
          // The events WebKit sends the control it presses, without the focus `click` adds.
          press: async () => {
            for (const type of [
              "pointerdown",
              "mousedown",
              "pointerup",
              "mouseup",
              "click",
            ]) {
              await triggerEvent(".d-select__label-sink", type);
            }
          },
        },
      ]) {
        await render(
          <template>
            <label class="field-label">
              <span class="field-text">Choice</span>
              <FrameHost @value={{1}} @variant="button" />
            </label>
          </template>
        );

        await press();
        assert.dom("[role='listbox']").exists(`${name} opens the panel`);
      }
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
        .dom("[role='option'][aria-selected='true']")
        .doesNotExist(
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

    for (const { name, caretIcon, closed, open, turn, kept } of [
      {
        name: "the default caret keeps its glyph and turns over while open",
        caretIcon: undefined,
        closed: "angle-down",
        open: "angle-down",
        turn: "180deg",
        kept: true,
      },
      {
        name: "@caretIcon hash of one glyph pointing two ways turns it instead of swapping",
        caretIcon: { open: "chevron-up", closed: "chevron-down" },
        closed: "chevron-down",
        open: "chevron-down",
        turn: "180deg",
        kept: true,
      },
      {
        name: "@caretIcon hash a quarter apart turns the caret a quarter",
        caretIcon: { open: "chevron-up", closed: "chevron-right" },
        closed: "chevron-right",
        open: "chevron-right",
        turn: "-90deg",
        kept: true,
      },
      {
        name: "@caretIcon pair whose glyphs aren't one glyph turned swaps",
        caretIcon: { open: "hand-point-down", closed: "hand-point-right" },
        closed: "hand-point-right",
        open: "hand-point-down",
        turn: "none",
        kept: false,
      },
      {
        name: "@caretIcon sideways pair that right-to-left layouts don't mirror swaps",
        caretIcon: {
          open: "circle-chevron-down",
          closed: "circle-chevron-right",
        },
        closed: "circle-chevron-right",
        open: "circle-chevron-down",
        turn: "none",
        kept: false,
      },
      {
        name: "@caretIcon string uses one glyph in both states",
        caretIcon: "caret-down",
        closed: "caret-down",
        open: "caret-down",
        turn: "none",
        kept: true,
      },
      {
        name: "@caretIcon with only an open glyph swaps from the default closed glyph",
        caretIcon: { open: "chevron-up" },
        closed: "angle-down",
        open: "chevron-up",
        turn: "none",
        kept: false,
      },
      {
        name: "@caretIcon with only a closed glyph swaps to the default open glyph",
        caretIcon: { closed: "chevron-down" },
        closed: "chevron-down",
        open: "angle-up",
        turn: "none",
        kept: false,
      },
    ]) {
      test(name, async function (assert) {
        await render(
          <template>
            <FrameHost
              @caretIcon={{caretIcon}}
              @value={{1}}
              @variant="static"
            />
          </template>
        );

        assert
          .dom(".d-select__caret")
          .hasClass(`d-icon-${closed}`, "the closed caret");
        const closedCaret = find(".d-select__caret");

        await click("[role='combobox']");

        assert
          .dom(".d-select__caret")
          .hasClass(`d-icon-${open}`, "the open caret");
        assert.strictEqual(
          getComputedStyle(find(".d-select__caret")).rotate,
          turn,
          "the open caret's turn"
        );
        assert.strictEqual(
          find(".d-select__caret") === closedCaret,
          kept,
          "a caret that keeps its glyph stays the same element, so its turn can animate"
        );
      });
    }

    test("a value change keeps the caret element, so it never replays its entrance", async function (assert) {
      await render(
        <template>
          <FrameHost @multiple={{true}} @value={{array 1 2}} />
        </template>
      );
      const caret = find(".d-select__caret");

      await click(".d-select__chip .d-select__chip-remove");

      assert.dom(".d-select__chip").exists({ count: 1 }, "a chip was removed");
      assert.strictEqual(
        find(".d-select__caret"),
        caret,
        "the caret is the same element"
      );
    });

    test("a quarter turn goes the other way in a right-to-left layout", async function (assert) {
      const caretIcon = { open: "angle-down", closed: "angle-right" };
      await render(
        <template>
          <div class="rtl">
            <FrameHost
              @caretIcon={{caretIcon}}
              @value={{1}}
              @variant="static"
            />
          </div>
        </template>
      );
      await click("[role='combobox']");

      assert.strictEqual(
        getComputedStyle(find(".d-select__caret")).rotate,
        "-90deg",
        "the mirrored caret turns back to point down"
      );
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

    test("a single static or button trigger is as wide as its value, cut short when too long, and the others fill the field", async function (assert) {
      const items = [
        { id: 1, name: "Short" },
        {
          id: 2,
          name: "A held value much longer than the field it sits in, which is only 400 pixels wide",
        },
      ];
      const width = () => find(".d-select__trigger").offsetWidth;
      const renderSelect = (variant, value, multiple = false) =>
        render(
          <template>
            <div class="field" style="width: 400px">
              <DSelect
                @identifier="test-select"
                @multiple={{multiple}}
                @options={{items}}
                @value={{value}}
                @variant={{variant}}
              />
            </div>
          </template>
        );

      for (const name of ["static", "button"]) {
        await renderSelect(name, 1);
        const field = find(".field").offsetWidth;
        assert.true(
          width() < field / 2,
          `a ${name} trigger fits a short value (${width()}px of ${field}px)`
        );

        await renderSelect(name, 2);
        assert.strictEqual(
          width(),
          field,
          `a ${name} trigger holding a long value stops at the field's width`
        );

        const value = find(".d-select__value");
        assert.notStrictEqual(
          getComputedStyle(value).overflowX,
          "visible",
          `a ${name} trigger's long value is clipped to the trigger`
        );
        assert.strictEqual(
          getComputedStyle(value).textOverflow,
          "ellipsis",
          `a ${name} trigger's long value is cut short with an ellipsis`
        );
      }

      await renderSelect("typeahead", 1);
      assert.strictEqual(width(), 400, "a typeahead fills the field");

      await renderSelect("static", [1], true);
      assert.strictEqual(width(), 400, "a multiple static fills the field");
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
        .dom(".d-select__trigger")
        .hasClass("--has-value", "the trigger is marked as holding values");
      assert
        .dom("[role='listbox']")
        .doesNotExist("the locked multi select stays closed");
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

    test("locking a control while it is open closes the overlay", async function (assert) {
      class LockHost extends Component {
        @tracked locked = false;

        @action
        lock() {
          this.locked = true;
        }

        <template>
          <button class="do-lock" type="button" {{on "click" this.lock}}>
            lock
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

      await render(<template><LockHost /></template>);

      await click("[role='combobox']");
      assert.dom("[role='listbox']").exists("the control opens");

      await click(".do-lock");
      assert
        .dom("[role='listbox']")
        .doesNotExist(
          "becoming disabled while open closes the overlay so its content can't be used"
        );
    });

    test("a locked option ignores activation until it is unlocked", async function (assert) {
      // Closing on lock awaits the exit animation, so the lock must gate activation itself.
      const { engine } = controlledEngine();
      const descriptor = engine.buildRows(ITEMS)[1];

      class LockedItemHost extends Component {
        @tracked locked = true;

        @action
        unlock() {
          this.locked = false;
        }

        <template>
          <button class="do-unlock" type="button" {{on "click" this.unlock}}>
            unlock
          </button>
          <ul role="listbox">
            <SelectOptionContent
              @descriptor={{descriptor}}
              @engine={{engine}}
              @locked={{this.locked}}
            >
              {{descriptor.record.name}}
            </SelectOptionContent>
          </ul>
        </template>
      }

      await render(<template><LockedItemHost /></template>);

      await click("[role='option']");
      assert.strictEqual(
        engine.value,
        null,
        "activating a locked option does not change the value"
      );

      await click(".do-unlock");
      await click("[role='option']");
      assert.strictEqual(
        engine.value,
        2,
        "the same option activates once the lock is lifted"
      );
    });
  }
);
module(
  "Integration | ui-kit | select | DSelect | trigger display",
  function (hooks) {
    setupRenderingTest(hooks);

    test("a trigger drawn as a field keeps its focus ring while open", async function (assert) {
      await render(
        <template>
          <DSelect class="ring-static" @options={{ITEMS}} @variant="static" />
          <DSelect class="ring-button" @options={{ITEMS}} @variant="button" />
          <DSelect class="ring-typeahead" @options={{ITEMS}} />
        </template>
      );
      const trigger = (name) =>
        find(
          `.ring-${name}.d-select__trigger, .ring-${name} .d-select__trigger`
        );
      const outline = (name) => getComputedStyle(trigger(name)).outlineStyle;

      for (const name of ["static", "button", "typeahead"]) {
        await click(trigger(name));
        assert.strictEqual(
          outline(name),
          "solid",
          `${name}: ringed while open`
        );
        await triggerKeyEvent(document.activeElement, "keydown", "Escape");
      }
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

    for (const { name, value, variant } of [
      {
        name: "@iconOnly suppresses the label on a static single-select",
        value: 2,
        variant: "static",
      },
      {
        name: "@iconOnly also applies to the button variant",
        value: undefined,
        variant: "button",
      },
    ]) {
      test(name, async function (assert) {
        await render(
          <template>
            <DSelect
              @icon="gear"
              @iconOnly={{true}}
              @options={{ITEMS}}
              @texts={{hash ariaLabel="Settings"}}
              @value={{value}}
              @variant={{variant}}
            />
          </template>
        );

        assert
          .dom(".d-select__trigger.--icon-only")
          .exists("the trigger opts into the icon-only layout");
        assert
          .dom(".d-select__leading-icon.d-icon-gear")
          .exists("the leading icon renders");
        assert
          .dom(".d-select__caret")
          .exists("the caret still renders by default");
        assert
          .dom(".d-select__value")
          .doesNotExist("the selected value text is suppressed");
        assert
          .dom(".d-select__placeholder")
          .doesNotExist("no placeholder text renders either");
      });
    }

    test("the icon-only trigger's accessible name comes from the ariaLabel text", async function (assert) {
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
          "the label-less trigger is named by the ariaLabel text for assistive tech"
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
        .dom(".d-select__trigger.--control")
        .doesNotExist("nor is its root drawn as a control");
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

    test("@iconOnly without an ariaLabel text is ignored with a warning", async function (assert) {
      const warn = sinon.stub(console, "warn");

      try {
        await render(
          <template>
            <DSelect
              @icon="gear"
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
          warn.calledWithMatch("iconOnly requires an ariaLabel"),
          "a warning names the missing label"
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
  }
);
module(
  "Integration | ui-kit | select | DSelect | control trigger naming",
  function (hooks) {
    setupRenderingTest(hooks);

    // aria-label replaces a button's name from its contents, so the name must carry the value too.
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
        )
        .doesNotHaveClass("--has-value", "nor is it marked as holding one");
    });

    test("a static control root names only the field, since the combobox exposes its value", async function (assert) {
      await render(
        <template>
          <DSelect
            @options={{ITEMS}}
            @texts={{hash ariaLabel="Category"}}
            @value={{1}}
            @variant="static"
          />
        </template>
      );

      assert
        .dom(".d-select[role='combobox']")
        .hasAria("label", "Category", "the root names the field alone");
    });
  }
);
module(
  "Integration | ui-kit | select | DSelect | keyboard clear parity",
  function (hooks) {
    setupRenderingTest(hooks);

    // The typeahead's input holds the held label, so clearing takes two steps: empty the field,
    // then press Backspace.
    test("Backspace only clears a single selection once the query is empty", async function (assert) {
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

      await fillIn("[role='combobox']", "Ban");
      await triggerKeyEvent("[role='combobox']", "keydown", "Backspace");
      assert
        .dom("[role='option'][aria-selected='true']")
        .exists("a non-empty query means Backspace is ordinary text editing");

      await fillIn("[role='combobox']", "");
      await triggerKeyEvent("[role='combobox']", "keydown", "Backspace");
      assert
        .dom("[role='listbox']")
        .exists("the list is still open after clearing");
      assert
        .dom("[role='option'][aria-selected='true']")
        .doesNotExist(
          "once the query is empty, Backspace clears the value, matching select-kit's gesture"
        );
    });
  }
);
module(
  "Integration | ui-kit | select | DSelect | control variant keyboard clear",
  function (hooks) {
    setupRenderingTest(hooks);

    // A control variant has no query, so Backspace or Delete on the closed trigger clears it.
    // Nothing else tells a screen reader that the value is gone.
    test("Backspace or Delete on a closed control trigger clears the value in the default clear mode, and says so", async function (assert) {
      const announce = sinon.spy(
        getOwner(this).lookup("service:a11y"),
        "announce"
      );

      for (const { variant, key } of [
        { variant: "static", key: "Backspace" },
        { variant: "button", key: "Delete" },
      ]) {
        announce.resetHistory();
        await render(
          <template><Host @value={{2}} @variant={{variant}} /></template>
        );

        await focus(".d-select__trigger");
        await triggerKeyEvent(".d-select__trigger", "keydown", key);

        assert
          .dom(".d-select__placeholder")
          .exists(
            `${key} on ${variant}: the trigger falls back to its placeholder once cleared`
          );
        assert.strictEqual(
          announce.withArgs(i18n("d_select.selection_cleared"), "polite")
            .callCount,
          1,
          `${key} on ${variant}: the reader is told the value is gone`
        );
      }
    });
  }
);
const TRIGGER = ".d-select__trigger";
for (const drawn of [false, true]) {
  module(
    `Integration | ui-kit | select | DSelect | ${drawn ? "caption text" : "@ariaLabelledBy"}`,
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
  "Integration | ui-kit | select | DSelect | trigger icons",
  function (hooks) {
    setupRenderingTest(hooks);

    const OPTIONS = [
      selectOption({ id: 1, name: "Apple" }, { icon: "far-heart" }),
      { id: 2, name: "Banana" },
    ];
    const selectionIcons = () =>
      findAll(".d-select__trigger .d-select__selection-icon");

    /** Whether `first` appears before `text` in the container's HTML. */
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
      assert
        .dom(".d-select__trigger")
        .doesNotIncludeText("Apple", "the label is the input's value alone");

      await click("[role='combobox']");
      assert.strictEqual(selectionIcons().length, 1, "drawn while focused");
      assert
        .dom(".d-select__trigger")
        .doesNotIncludeText("Apple", "focus draws no label beside the input");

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

    test("@iconOnly without @icon is ignored with one warning", async function (assert) {
      const warn = sinon.stub(console, "warn");
      const held = tracked(2);

      try {
        await render(
          <template>
            <DSelect
              @iconOnly={{true}}
              @options={{OPTIONS}}
              @texts={{hash ariaLabel="Fruit"}}
              @value={{held.value}}
              @variant="static"
            />
          </template>
        );
        held.value = 1;
        await settled();
        held.value = 2;
        await settled();

        assert
          .dom(".d-select__trigger.--icon-only")
          .doesNotExist("the trigger keeps its text layout");
        assert.dom(".d-select__value").hasText("Banana", "the value shows");
        assert.strictEqual(
          warn.args.filter(([message]) =>
            String(message).includes("iconOnly requires an icon")
          ).length,
          1,
          "a warning names what is missing, once however often the value changes"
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
module("Integration | ui-kit | select | DSelect | none held", function (hooks) {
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
module("Integration | ui-kit | select | DSelect | menu item", function (hooks) {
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

    await render(
      <template>
        <DSelect
          @menuItem={{true}}
          @onChange={{noop}}
          @options={{ITEMS}}
          @placement="bottom-start"
          @value={{1}}
          @variant="static"
        />
      </template>
    );
    await click(TRIGGER);
    assert
      .dom("[data-placement]")
      .hasAttribute(
        "data-placement",
        "bottom-start",
        "an explicit @placement wins"
      );
  });

  test("a right-to-left menu item opens its list to the left", async function (assert) {
    // Arrow keys follow the trigger's dir, and placement follows the rtl class on <html>, so set
    // both.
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

  test("Up and Down wrap around a menu item's list, and the arrow back toward the row closes it", async function (assert) {
    await renderMenuItem();
    await focus(TRIGGER);
    await triggerKeyEvent(TRIGGER, "keydown", "ArrowRight");

    assert.dSelect(".d-select").isOpen("the list is open");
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

    await triggerKeyEvent(TRIGGER, "keydown", "ArrowLeft");

    assert.dSelect(".d-select").isClosed("Left closes the list");
    assert.dom(TRIGGER).isFocused("focus stays on the row");
  });
});
module(
  "Integration | ui-kit | select | DSelect | opens on insert",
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
        </template>
      );

      assert.dSelect(".--off").isClosed();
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
