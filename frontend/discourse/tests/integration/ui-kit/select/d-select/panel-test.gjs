import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import {
  click,
  fillIn,
  find,
  findAll,
  focus,
  getRootElement,
  render,
  settled,
  triggerKeyEvent,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { forceMobile } from "discourse/lib/mobile";
import { capabilities } from "discourse/services/capabilities";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { settledAfterFrame } from "discourse/tests/helpers/qunit-helpers";
import dSelect, {
  settledWhileLoading,
} from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import {
  ITEMS,
  optionWithText,
  withoutOptionFocusout,
} from "discourse/tests/helpers/ui-kit/select/d-select-hosts";
import {
  allowTransitions,
  finishTransitions,
  normalMotion,
  slowMotion,
} from "discourse/tests/helpers/ui-kit/select/d-select-motion";
import { enableVirtualization } from "discourse/ui-kit/-internals/windowing/virtualizer";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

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
      @minChars={{@minChars}}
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
  "Integration | ui-kit | select | DSelect | panel filter naming",
  function (hooks) {
    setupRenderingTest(hooks);

    // A placeholder is an unreliable name, so the filter needs its own.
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
const serverLoad = () => ITEMS;
const serverResolve = (values) =>
  ITEMS.filter((item) => values.includes(item.id));
/** A controlled multi host that loads from the server and resolves held ids on its own. */
class CompactHost extends Component {
  @tracked value = this.args.value ?? [];

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @load={{serverLoad}}
      @multiple={{true}}
      @onChange={{this.onChange}}
      @resolveValues={{serverResolve}}
      @texts={{hash ariaLabel="Fruit"}}
      @value={{this.value}}
      @variant={{@variant}}
    />
  </template>
}
const TRIGGER = ".d-select__trigger";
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
          <span class="test-query">{{state.appliedFilter}}</span>
          <span class="test-pending">{{if state.pending "yes" "no"}}</span>
          <span class="test-skeleton">
            {{~if state.showingSkeleton "yes" "no"~}}
          </span>
        </span>
      </:listHeader>
      <:footer as |state|>
        <span class="test-footer">query:{{state.appliedFilter}}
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
  "Integration | ui-kit | select | DSelect | hideSelected and listHeader",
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

    for (const { name, mobile, variant, opener, held } of [
      {
        name: "hide selected: a desktop typeahead keeps held items as trigger chips only",
        opener: ".d-select__input",
        held: `${TRIGGER} .d-select__chip[data-name='Apple']`,
      },
      {
        name: "hide selected: the mobile modal lists held items only as field chips",
        mobile: true,
        opener: ".d-select",
        held: ".d-modal .d-select__chips .d-select__chip[data-name='Apple']",
      },
      {
        name: "hide selected: a local static list shows its strip so held items stay reachable",
        variant: "static",
        opener: TRIGGER,
        held: ".d-select__panel .d-select__strip",
      },
    ]) {
      test(name, async function (assert) {
        if (mobile) {
          forceMobile();
        }
        await render(
          <template>
            <PanelBlocksHost
              @hideSelected={{true}}
              @value={{array 1}}
              @variant={{variant}}
            />
          </template>
        );
        await click(opener);

        assert.false(
          optionNames().includes("Apple"),
          "the held row is omitted"
        );
        assert
          .dom(held)
          .exists("the held item stays reachable outside the list")
          .includesText("Apple");
      });
    }

    test("list header: state separates a pending search from a showing skeleton, which a slow first load shows too", async function (assert) {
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
      holding = true;
      try {
        click(TRIGGER);
        await waitUntil(
          () => find(".test-skeleton")?.textContent.trim() === "yes",
          { timeout: 2000 }
        );
        assert.true(true, "a slow first load reports its skeleton");
      } finally {
        release();
      }
      await settled();
      const search = find(".d-select__panel .d-select__filter");
      assert.dom(".test-pending").hasText("no", "nothing is in flight at rest");
      assert.dom(".test-skeleton").hasText("no", "the first page clears it");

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

      await fillIn(".d-select__panel .d-select__filter", "an");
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
  "Integration | ui-kit | select | DSelect | panel field",
  function (hooks) {
    setupRenderingTest(hooks);

    const PANEL = ".d-select__content";
    const panelInput = () =>
      find(`${PANEL} .d-select__chips .d-select__filter`);
    const panelChips = () =>
      findAll(`${PANEL} .d-select__chips .d-select__chip`);
    const panelChipButtons = () =>
      findAll(`${PANEL} .d-select__chips .d-select__chip-remove`);

    test("panel field: a button popup holds its chips in the focused search field", async function (assert) {
      await render(
        <template>
          <CompactHost @value={{array 1 2}} @variant="button" />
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
        .hasAttribute(
          "role",
          "combobox",
          "the open panel's input is a combo box"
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
      await render(
        <template>
          <CompactHost @value={{array 1}} @variant="button" />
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
      await render(
        <template>
          <CompactHost @value={{array 1}} @variant="button" />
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

    for (const [variant, control, mobile] of [
      ["typeahead", `${TRIGGER} .d-select__input`],
      ["button", `${PANEL} .d-select__input`],
      ["static", TRIGGER],
      // The modal hides the trigger, so focus stays inside the dialog.
      ["static", ".d-modal", true],
    ]) {
      test(`a touch screen reader's last pick with @hideSelected moves focus to the ${variant} control${mobile ? " in the mobile modal" : ""}`, async function (assert) {
        sinon.stub(capabilities, "isIOS").value(true);
        if (mobile) {
          forceMobile();
        }
        const last = ITEMS.at(-1);
        const held = tracked(ITEMS.slice(0, -1).map((item) => item.id));
        const onChange = (value) => (held.value = value);
        await render(
          <template>
            <DSelect
              @hideSelected={{true}}
              @multiple={{true}}
              @onChange={{onChange}}
              @options={{ITEMS}}
              @value={{held.value}}
              @variant={{variant}}
            />
          </template>
        );
        const press = async (element) => {
          element.dispatchEvent(
            new MouseEvent("click", {
              bubbles: true,
              cancelable: true,
              detail: 0,
            })
          );
          await settled();
        };
        await press(find(TRIGGER));
        const row = find(`${PANEL} [role='option']`);
        // The reader's own cursor moves real focus to the row.
        row.focus();
        const restore = withoutOptionFocusout();
        await press(row);
        restore();

        assert.true(held.value.includes(last.id), "the row is picked");
        const holder = find(control);
        const active = document.activeElement;
        assert.true(
          mobile ? holder.contains(active) : holder === active,
          `focus is on ${active.className}`
        );
      });
    }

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
      const search = find(`${PANEL} .d-select__filter`);
      await triggerKeyEvent(search, "keydown", "Backspace");
      assert
        .dom(`${PANEL} [role='option'][aria-selected='true']`)
        .exists({ count: 2 }, "no held item is removed out of sight");
    });

    for (const [reason, chipsArg, minChars] of [
      ["@panelChips opts a local popup into", true, undefined],
      ["@minChars, which can hide every row, gives a local popup", false, 2],
    ]) {
      test(`panel chips: ${reason} field chips`, async function (assert) {
        await render(
          <template>
            <FrameHost
              @minChars={{minChars}}
              @multiple={{true}}
              @panelChips={{chipsArg}}
              @value={{array 1 2}}
              @variant="button"
            />
          </template>
        );
        await click(TRIGGER);
        assert
          .dom(`${PANEL} .d-select__chip`)
          .exists({ count: 2 }, "the search field carries the held items");
        assert
          .dom(TRIGGER)
          .hasAttribute("data-selection-removal", "panel-chips");
      });
    }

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
      await render(
        <template>
          <CompactHost @value={{array 1}} @variant="button" />
        </template>
      );
      await click(TRIGGER);

      await triggerKeyEvent(panelInput(), "keydown", "Escape");

      assert.dom(PANEL).doesNotExist("Escape closes the popup");
    });

    test("panel field: the mobile modal holds its chips in the search field", async function (assert) {
      forceMobile();
      await render(<template><CompactHost @value={{array 1 2}} /></template>);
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
        .dom(`${field} .d-select__filter`)
        .hasAttribute(
          "role",
          "combobox",
          "the modal's input is a combo box beside the chips"
        );
    });

    test("panel field: a single button popup clears its value with Backspace", async function (assert) {
      await render(
        <template><FrameHost @value={{1}} @variant="button" /></template>
      );
      assert.dom(TRIGGER).includesText("Apple", "the value shows at rest");
      await click(TRIGGER);
      const field = find(`${PANEL} .d-select__filter`);
      assert.strictEqual(
        document.activeElement,
        field,
        "the search is focused"
      );

      await triggerKeyEvent(field, "keydown", "Backspace");
      assert
        .dom(TRIGGER)
        .doesNotIncludeText("Apple", "Backspace clears the single value");
    });
  }
);

module(
  "Integration | ui-kit | select | DSelect | panel height",
  function (hooks) {
    setupRenderingTest(hooks);

    const MANY = Array.from({ length: 30 }, (_, index) => ({
      id: index + 1,
      name: `Gizmo ${index + 1}`,
    }));
    const PANEL = ".d-select__panel";
    let restoreTransitions = null;
    let themeStyle = null;

    hooks.beforeEach(function () {
      restoreTransitions = allowTransitions();
    });

    hooks.afterEach(function () {
      restoreTransitions();
      normalMotion();
      themeStyle?.remove();
      themeStyle = null;
    });

    /** Opens a typeahead over many options. */
    async function open() {
      await render(
        <template><DSelect @options={{MANY}} @variant="typeahead" /></template>
      );
      await click("[role='combobox']");
    }

    /** The height transition running on the panel, if any. */
    function heightTransition() {
      return find(PANEL)
        .getAnimations()
        .find((animation) => animation.transitionProperty === "height");
    }

    /** Ends the panel's ease and waits for the panel to take its own height again. */
    async function finishEase() {
      finishTransitions(find(PANEL));
      await waitUntil(() => !find(PANEL).classList.contains("--sizing"), {
        timeout: 1000,
      });
    }

    test("the stylesheet's transition eases the panel between its old and new heights", async function (assert) {
      slowMotion();
      await open();
      const before = getComputedStyle(find(PANEL)).height;

      await fillIn("[role='combobox']", "zzz");
      assert.dom(".d-select__empty").exists("the list gave way to a message");
      const [from, to] = heightTransition().effect.getKeyframes();

      assert.strictEqual(from.height, before, "it starts at the old height");
      assert.dom(PANEL).hasClass("--sizing", "the panel clips while it eases");
      assert
        .dom(PANEL)
        .doesNotHaveClass("--sizing-gutter", "no list will scroll afterwards");

      await finishEase();
      assert.strictEqual(
        to.height,
        getComputedStyle(find(PANEL)).height,
        "it ends at the content's own height"
      );
      assert.strictEqual(
        find(PANEL).style.height,
        "",
        "the panel takes its own height again"
      );
    });

    test("a list that resizes with the panel never stands in for the panel's height", async function (assert) {
      slowMotion();
      await render(
        <template>
          <DSelect @options={{MANY}} @variant="typeahead">
            <:listHeader>Gizmos in stock</:listHeader>
          </DSelect>
        </template>
      );
      await click("[role='combobox']");
      await finishEase();
      // A narrower panel resizes the list too, and nothing in the panel changed to say so.
      find(PANEL).style.width = `${find(PANEL).offsetWidth - 40}px`;
      await settledAfterFrame();
      const before = find(PANEL).offsetHeight;
      assert.true(
        find(`${PANEL} > .d-virtual-list`).offsetHeight < before - 1,
        "the header makes the panel taller than its list"
      );

      await fillIn("[role='combobox']", "zzz");
      const [from] = heightTransition().effect.getKeyframes();
      assert.true(
        Math.abs(parseFloat(from.height) - before) <= 1,
        `the ease starts at the panel's height, not the list's (${before}px, from ${from.height})`
      );
      await finishEase();
    });

    test("rows that take their real height while the panel eases turn the ease, without finishing it first", async function (assert) {
      slowMotion();
      const few = MANY.slice(0, 5);
      await render(
        <template><DSelect @options={{few}} @variant="typeahead" /></template>
      );
      await click("[role='combobox']");
      await finishEase();
      await fillIn("[role='combobox']", "Gizmo 1");
      const target = () =>
        parseFloat(heightTransition()?.effect.getKeyframes()[1].height);
      const first = target();

      // Rows are first drawn at an estimated height and measured a moment later.
      find(".d-select__option").style.height = "80px";
      await waitUntil(() => target() !== first, { timeout: 1000 }).catch(
        () => {}
      );
      const turned = target();
      assert.notStrictEqual(
        turned,
        first,
        `the running ease turns toward the rows' real height (aimed at ${first}px)`
      );

      finishTransitions(find(PANEL));
      await settledAfterFrame();
      assert.strictEqual(
        heightTransition(),
        undefined,
        "no second ease follows to correct the first"
      );
      assert.true(
        Math.abs(find(PANEL).offsetHeight - turned) <= 1,
        `the turned ease ends at the rows' real height (${turned}px, now ${find(PANEL).offsetHeight}px)`
      );
    });

    test("the panel eases to its height to the fraction of a pixel, so it does not snap when it lets go", async function (assert) {
      slowMotion();
      const few = MANY.slice(0, 5);
      themeStyle = document.createElement("style");
      themeStyle.textContent =
        ".d-select__panel .d-select__option { box-sizing: border-box; height: 40.3px; }";
      document.head.append(themeStyle);
      await render(
        <template><DSelect @options={{few}} @variant="typeahead" /></template>
      );
      await click("[role='combobox']");
      await finishEase();
      await fillIn("[role='combobox']", "zzz");
      await finishEase();
      await fillIn("[role='combobox']", "");
      const [, to] = heightTransition().effect.getKeyframes();
      await finishEase();

      const own = parseFloat(getComputedStyle(find(PANEL)).height);
      assert.notStrictEqual(
        own % 1,
        0,
        "the panel's own height has a fraction"
      );
      assert.true(
        Math.abs(parseFloat(to.height) - own) < 0.05,
        `the ease ends at the panel's own height (${to.height}, settled at ${own}px)`
      );
    });

    test("a panel that opens while its list places its rows is never held at no height", async function (assert) {
      slowMotion();
      enableVirtualization();
      const few = MANY.slice(0, 5);
      await render(
        <template><DSelect @options={{few}} @variant="typeahead" /></template>
      );
      const heights = [];
      const watch = new MutationObserver(() => {
        const panel = document.querySelector(PANEL);
        if (!panel) {
          return;
        }
        if (panel.style.height) {
          heights.push(panel.style.height);
        }
        const row = panel.querySelector(".d-select__option");
        if (row && !row.style.height) {
          // The list measured the row before this, so it places it again a frame later.
          row.style.height = "120px";
        }
      });
      watch.observe(document.body, {
        attributeFilter: ["style"],
        childList: true,
        subtree: true,
      });
      await click("[role='combobox']");
      await finishEase();
      watch.disconnect();

      assert.false(
        heights.includes("0px"),
        `the panel is never held at no height (held at ${heights.join(", ") || "nothing"})`
      );
    });

    test("the panel waits for the list to place its rows before it takes their height", async function (assert) {
      slowMotion();
      // The windowed list places its rows from the heights it measured, as in production.
      enableVirtualization();
      const few = MANY.slice(0, 5);
      await render(
        <template><DSelect @options={{few}} @variant="typeahead" /></template>
      );
      await click("[role='combobox']");
      await finishEase();
      await fillIn("[role='combobox']", "zzz");
      await finishEase();

      // A row changes height after the list measured it, as when a scrollbar that showed for
      // a moment goes away and its text unwraps. The list places it again a frame later.
      const resize = new MutationObserver(() => {
        const row = document.querySelector(`${PANEL} .d-select__option`);
        if (row) {
          resize.disconnect();
          row.style.height = "120px";
        }
      });
      resize.observe(find(PANEL), { childList: true, subtree: true });
      // Every height an ease aims at, as it starts.
      const aims = [];
      const eases = new MutationObserver(() => {
        const aim = heightTransition()?.effect.getKeyframes()[1].height;
        if (aim && aims.at(-1) !== aim) {
          aims.push(aim);
        }
      });
      eases.observe(find(PANEL), { attributeFilter: ["style"] });
      await fillIn("[role='combobox']", "");
      resize.disconnect();
      await waitUntil(() => heightTransition(), { timeout: 1000 });

      for (let ease = 0; ease < 5 && heightTransition(); ease++) {
        finishTransitions(find(PANEL));
        await settledAfterFrame();
      }
      eases.disconnect();
      assert.deepEqual(
        aims,
        [`${find(PANEL).offsetHeight}px`],
        "the panel eases once, to the height it settles at"
      );
    });

    test("a list that will scroll keeps its scrollbar's room while the panel eases", async function (assert) {
      slowMotion();
      await open();
      await fillIn("[role='combobox']", "zzz");
      await finishEase();

      await fillIn("[role='combobox']", "");
      assert
        .dom(PANEL)
        .hasClass(
          "--sizing-gutter",
          "the gutter is kept, so rows keep their width"
        );
      await finishEase();
    });

    test("arrow keys keep the active row in view while the panel eases", async function (assert) {
      slowMotion();
      await open();
      await fillIn("[role='combobox']", "zzz");
      await finishEase();

      await fillIn("[role='combobox']", "");
      assert.dom(PANEL).hasClass("--sizing", "the panel is still easing");
      for (let step = 0; step < 6; step++) {
        await triggerKeyEvent("[role='combobox']", "keydown", "ArrowDown");
      }

      const list = find(`${PANEL} > .d-virtual-list`);
      const box = list.getBoundingClientRect();
      const row = find(".d-select__option.--active").getBoundingClientRect();
      assert.true(list.scrollTop > 0, "the list scrolled to follow the cursor");
      assert.true(row.top >= box.top - 0.5, "the active row's top is in view");
      assert.true(
        row.bottom <= box.bottom + 0.5,
        "the active row's bottom is in view"
      );
      await finishEase();
    });

    test("a theme's own transition on the panel never leaves it held at a height", async function (assert) {
      themeStyle = document.createElement("style");
      themeStyle.textContent =
        "#ember-testing .d-select__panel { transition: opacity 150ms; }";
      document.head.append(themeStyle);
      await open();

      await fillIn("[role='combobox']", "zzz");
      assert.dom(PANEL).doesNotHaveClass("--sizing", "nothing is clipped");
      assert.strictEqual(
        find(PANEL).style.height,
        "",
        "the panel takes its new height at once"
      );
    });

    test("a theme that turns off the height transition under a broader one never leaves the panel held", async function (assert) {
      themeStyle = document.createElement("style");
      themeStyle.textContent =
        "#ember-testing .d-select__panel { transition: all 150ms, height 0s; }";
      document.head.append(themeStyle);
      await open();

      await fillIn("[role='combobox']", "zzz");
      await settledAfterFrame();
      assert.dom(PANEL).doesNotHaveClass("--sizing", "nothing is clipped");
      assert.strictEqual(
        find(PANEL).style.height,
        "",
        "the panel takes its new height"
      );

      await fillIn("[role='combobox']", "");
      await settledAfterFrame();
      assert.true(
        find(PANEL).offsetHeight > 100,
        "a later change still reaches the panel"
      );
    });

    test("a change made in an animation frame never shows the new height before the ease", async function (assert) {
      slowMotion();
      await open();
      const before = find(PANEL).offsetHeight;
      const seen = [];
      const observer = new ResizeObserver((entries) =>
        seen.push(Math.round(entries.at(-1).borderBoxSize[0].blockSize))
      );
      observer.observe(find(PANEL));
      try {
        await new Promise((resolve) =>
          requestAnimationFrame(() => {
            fillIn("[role='combobox']", "zzz").then(resolve);
          })
        );
        await settledAfterFrame();

        assert.dom(".d-select__empty").exists("the list gave way to a message");
        assert.true(
          seen.every((height) => height >= before - 1),
          `the panel was laid out only at its old height before the ease (saw ${seen.join(", ")})`
        );
      } finally {
        observer.disconnect();
      }
      await finishEase();
    });

    test("without motion the panel takes its new height at once", async function (assert) {
      await open();
      await fillIn("[role='combobox']", "zzz");

      assert.strictEqual(
        heightTransition(),
        undefined,
        "nothing animates the height"
      );
      assert.dom(PANEL).doesNotHaveClass("--sizing", "nothing is clipped");
      assert.strictEqual(
        find(PANEL).style.height,
        "",
        "the panel is not held at a height"
      );
    });
  }
);

module(
  "Integration | ui-kit | select | DSelect | reload skeleton",
  function (hooks) {
    setupRenderingTest(hooks);

    const MANY = Array.from({ length: 30 }, (_, index) => ({
      id: index + 1,
      name: `Gizmo ${index + 1}`,
    }));
    const PANEL = ".d-select__panel";
    const LIST = `${PANEL} > .d-virtual-list`;
    const LOADING = `${PANEL} > .d-select__listbox.--loading`;
    const HINT = "Type to narrow";
    let restoreTransitions = null;
    let themeStyle = null;
    let openAnswers = [];

    hooks.beforeEach(function () {
      restoreTransitions = allowTransitions();
    });

    hooks.afterEach(function () {
      // Runs before the rendering teardown, which would wait for a load left open forever.
      openAnswers.forEach((answer) => answer.resolve([]));
      openAnswers = [];
      restoreTransitions();
      normalMotion();
      themeStyle?.remove();
      themeStyle = null;
    });

    /**
     * A load answer the test resolves itself. A test that fails before resolving it would hang
     * the run, so teardown resolves any left open.
     */
    function pendingAnswer() {
      const answer = Promise.withResolvers();
      openAnswers.push(answer);
      return answer;
    }

    /** A limit text long enough to wrap, so the limit line is taller than the hint it replaces. */
    function wrapLimitLine() {
      themeStyle = document.createElement("style");
      themeStyle.textContent = ".d-select__limit { min-height: 3lh; }";
      document.head.append(themeStyle);
    }

    /** Ends the panel's ease, if one runs, and waits for the panel to take its own height. */
    async function finishEase() {
      finishTransitions(find(PANEL));
      await waitUntil(() => !find(PANEL).classList.contains("--sizing"), {
        timeout: 1000,
      });
    }

    /** The height transition running on the panel, if any. */
    function heightTransition() {
      return find(PANEL)
        .getAnimations()
        .find((animation) => animation.transitionProperty === "height");
    }

    /** Whether two heights in pixels match, allowing for rounding. */
    function near(actual, expected) {
      return Math.abs(actual - expected) <= 1;
    }

    /** Finds the held values among `MANY`, so a select can mount holding them. */
    const resolveValues = (ids) => MANY.filter((item) => ids.includes(item.id));

    /** A loader whose first answer is `MANY` at once and whose later answers wait. */
    function waitingAfterFirst() {
      const answers = [];
      let first = true;
      const load = () => {
        if (first) {
          first = false;
          return MANY;
        }
        const answer = pendingAnswer();
        answers.push(answer);
        return answer.promise;
      };
      return { answers, load };
    }

    /** The skeleton bars a sighted reader sees: counted rows and fillers on screen. */
    function shownBars() {
      return findAll(
        `${LOADING} > :is(.d-select__skeleton, .d-select__skeleton-filler)`
      ).filter((bar) => getComputedStyle(bar).display !== "none");
    }

    test("a reload keeps the list area's height, and the results ease the panel once", async function (assert) {
      slowMotion();
      const answer = pendingAnswer();
      const load = (filter) => (filter ? answer.promise : MANY);
      await render(
        <template><DSelect @load={{load}} @variant="typeahead" /></template>
      );
      await click("[role='combobox']");
      await settledWhileLoading();
      const listHeight = find(LIST).offsetHeight;

      // Don't settle: the panel is measured while skeleton rows stand in for the results.
      await dSelect().search("g", { settle: false });
      await dSelect().waitForLoadingList();
      await settledWhileLoading();

      assert.dom(PANEL).hasClass("--holding-list", "the list area is held");
      assert.true(
        near(find(LOADING).offsetHeight, listHeight),
        `the skeleton takes the old list's height (${listHeight}px, now ${find(LOADING).offsetHeight}px)`
      );
      const bars = shownBars();
      assert.true(
        bars.at(-1).getBoundingClientRect().bottom >=
          find(LOADING).getBoundingClientRect().bottom - 1,
        "the bars reach the bottom of the list area"
      );
      assert.true(
        bars.every(
          (bar) =>
            bar.getAttribute("role") === "presentation" &&
            bar.getAttribute("aria-hidden") === "true"
        ),
        "every bar is hidden from assistive technology"
      );
      assert.strictEqual(
        heightTransition(),
        undefined,
        "nothing eases while the skeleton stands in"
      );
      const held = getComputedStyle(find(PANEL)).height;

      answer.resolve(MANY.slice(0, 2));
      await settled();
      assert
        .dom(PANEL)
        .doesNotHaveClass("--holding-list", "the hold ends with the results");
      const [from] = heightTransition().effect.getKeyframes();
      assert.true(
        near(parseFloat(from.height), parseFloat(held)),
        `the results ease from the panel's own height (${held}, eased from ${from.height})`
      );
      await finishEase();
    });

    test("without motion, a reload holds the list area, and a first load fills only its own rows", async function (assert) {
      const answers = [];
      const load = () => {
        const answer = pendingAnswer();
        answers.push(answer);
        return answer.promise;
      };
      await render(
        <template>
          <DSelect
            @load={{load}}
            @texts={{hash typeHint=HINT}}
            @variant="typeahead"
          />
        </template>
      );
      const opening = click("[role='combobox']");
      await dSelect().waitForLoadingList();
      await settledWhileLoading();
      assert
        .dom(PANEL)
        .doesNotHaveClass("--holding-list", "a first load has nothing to hold");
      assert.true(
        findAll(`${LOADING} > .d-select__skeleton-filler`).every(
          (filler) => getComputedStyle(filler).display === "none"
        ),
        "a first load shows no filler bars"
      );
      assert
        .dom(".d-select__type-hint-copy")
        .isNotVisible("a first load shows no copy of the hint");

      answers[0].resolve(MANY);
      await opening;
      await settledWhileLoading();
      const listHeight = find(LIST).offsetHeight;

      await dSelect().search("g", { settle: false });
      await dSelect().waitForLoadingList();
      await settledWhileLoading();
      assert.dom(PANEL).hasClass("--holding-list", "the list area is held");
      assert.true(
        near(find(LOADING).offsetHeight, listHeight),
        `the skeleton takes the old list's height (${listHeight}px, now ${find(LOADING).offsetHeight}px)`
      );
      assert.strictEqual(
        find(PANEL).style.height,
        "",
        "the panel itself is not pinned"
      );

      answers[1].resolve(MANY.slice(0, 2));
      await settled();
      assert
        .dom(PANEL)
        .doesNotHaveClass("--holding-list", "the hold ends with the results");
    });

    for (const motion of [true, false]) {
      test(`${motion ? "with" : "without"} motion, a pick that changes the field keeps the list area until the results land`, async function (assert) {
        if (motion) {
          slowMotion();
        }
        wrapLimitLine();
        const held = tracked([1]);
        const onChange = (value) => (held.value = value);
        const { answers, load } = waitingAfterFirst();
        await render(
          <template>
            <DSelect
              @load={{load}}
              @loadContext={{hash held=held.value}}
              @maximum={{2}}
              @multiple={{true}}
              @onChange={{onChange}}
              @resolveValues={{resolveValues}}
              @texts={{hash typeHint=HINT}}
              @value={{held.value}}
            />
          </template>
        );
        await click("[role='combobox']");
        await settledWhileLoading();
        assert.dom(".d-select__type-hint").hasText(HINT, "the hint shows");
        const listHeight = find(LIST).offsetHeight;
        const panelBefore = find(PANEL).offsetHeight;

        click(dSelect().optionElement(2));
        await dSelect().waitForLoadingList();
        await settledWhileLoading();
        if (motion) {
          await finishEase();
        }
        assert.dom(".d-select__limit").exists("the pick reached the maximum");
        assert.dom(PANEL).hasClass("--holding-list", "the list area is held");
        assert.true(
          near(find(LOADING).offsetHeight, listHeight),
          `the bars keep the old list's height (${listHeight}px, now ${find(LOADING).offsetHeight}px)`
        );
        assert.true(
          find(PANEL).offsetHeight > panelBefore + 1,
          "the panel grows by what the field gained"
        );
        assert
          .dom(".d-select__type-hint-copy")
          .doesNotExist("no hint at the maximum, so no copy of it");

        // The chip's remove button, as `remove()` clicks, without settling on the load.
        click(dSelect().chipElement(2).querySelector("button"));
        await waitUntil(() => !find(".d-select__limit"), { timeout: 1000 });
        await settledWhileLoading();
        if (motion) {
          await finishEase();
        }
        assert.dom(LOADING).exists("the list is still loading");
        assert
          .dom(PANEL)
          .hasClass("--holding-list", "a second change keeps the hold");
        assert.true(
          near(find(LOADING).offsetHeight, listHeight),
          `the bars still keep the old list's height (now ${find(LOADING).offsetHeight}px)`
        );

        answers.forEach((answer) => answer.resolve(MANY));
        await settled();
        assert.dom(PANEL).doesNotHaveClass("--holding-list");
      });
    }

    test("a pick with an empty search keeps a copy of the hint where the hint was", async function (assert) {
      const held = tracked([]);
      const onChange = (value) => (held.value = value);
      const { answers, load } = waitingAfterFirst();
      await render(
        <template>
          <DSelect
            @load={{load}}
            @loadContext={{hash held=held.value}}
            @multiple={{true}}
            @onChange={{onChange}}
            @resolveValues={{resolveValues}}
            @texts={{hash typeHint=HINT}}
            @value={{held.value}}
          />
        </template>
      );
      await click("[role='combobox']");
      await settledWhileLoading();
      const hintTop = find(".d-select__type-hint").getBoundingClientRect().top;
      const announce = sinon.spy(this.owner.lookup("service:a11y"), "announce");

      click(dSelect().optionElement(2));
      await dSelect().waitForLoadingList();
      await settledWhileLoading();
      assert.dom(".d-select__type-hint").doesNotExist("the real hint left");
      assert
        .dom(".d-select__type-hint-copy")
        .isVisible("a copy stands in for it")
        .hasText(HINT)
        .hasAttribute("aria-hidden", "true");
      assert.true(
        near(
          find(".d-select__type-hint-copy").getBoundingClientRect().top,
          hintTop
        ),
        "the copy sits where the hint was"
      );
      assert.false(announce.calledWith(HINT), "the copy is never spoken");

      answers.forEach((answer) => answer.resolve(MANY));
      await settled();
      assert
        .dom(".d-select__type-hint")
        .hasText(HINT, "the hint returns with the rows");
      assert.dom(".d-select__type-hint-copy").doesNotExist();
    });

    test("the hint leaves as the reader types, and comes back with the cleared search's rows", async function (assert) {
      const answers = [];
      const load = () => {
        const answer = pendingAnswer();
        answers.push(answer);
        return answer.promise;
      };
      await render(
        <template>
          <DSelect
            @load={{load}}
            @texts={{hash typeHint=HINT}}
            @variant="typeahead"
          />
        </template>
      );
      const opening = click("[role='combobox']");
      await dSelect().waitForLoadingList();
      answers[0].resolve(MANY);
      await opening;
      assert.dom(".d-select__type-hint").hasText(HINT, "the hint shows");

      await dSelect().search("g", { settle: false });
      assert.dom("[role='option']").exists("the old rows stay while it loads");
      assert
        .dom(".d-select__type-hint")
        .doesNotExist("the hint leaves with the keystroke");
      await waitUntil(() => answers.length === 2, { timeout: 1000 });
      answers[1].resolve(MANY.slice(0, 5));
      await settled();

      await dSelect().search("", { settle: false });
      assert
        .dom("[role='option']")
        .exists({ count: 5 }, "the typed search's rows stay while it loads");
      assert
        .dom(".d-select__type-hint")
        .doesNotExist("the hint does not label rows it doesn't belong to");
      await dSelect().waitForLoadingList();
      await settledWhileLoading();
      assert
        .dom(".d-select__type-hint-copy")
        .isVisible("a copy of the hint stands over the bars")
        .hasText(HINT);

      await waitUntil(() => answers.length === 3, { timeout: 1000 });
      answers[2].resolve(MANY);
      await settled();
      assert
        .dom(".d-select__type-hint")
        .hasText(HINT, "the hint returns with the rows it belongs to");
    });

    test("lines and messages around the list share the rows' spacing", async function (assert) {
      const few = MANY.slice(0, 5);
      await render(
        <template>
          <DSelect @options={{few}} @texts={{hash typeHint=HINT}} />
        </template>
      );
      await click("[role='combobox']");
      const padding = (selector) => {
        const style = getComputedStyle(find(selector));
        return {
          block: style.paddingTop,
          inline: style.paddingLeft,
        };
      };
      const row = padding(".d-select__option");

      assert.deepEqual(
        padding(".d-select__type-hint"),
        row,
        "the hint, in smaller type, still lines up with the rows"
      );
      await fillIn("[role='combobox']", "zzz");
      assert.deepEqual(
        padding(".d-select__empty"),
        row,
        "a message in the list's place is as tall as a row"
      );
    });

    test("the limit line looks like the type hint whose place it takes", async function (assert) {
      const held = tracked([1]);
      const onChange = (value) => (held.value = value);
      const few = MANY.slice(0, 5);
      await render(
        <template>
          <DSelect
            @maximum={{2}}
            @multiple={{true}}
            @onChange={{onChange}}
            @options={{few}}
            @texts={{hash typeHint=HINT}}
            @value={{held.value}}
          />
        </template>
      );
      await click("[role='combobox']");
      const look = (selector) => {
        const style = getComputedStyle(find(selector));
        return [
          "color",
          "font-size",
          "line-height",
          "padding-top",
          "padding-right",
          "padding-bottom",
          "padding-left",
          "border-bottom-width",
        ].map((property) => `${property}: ${style.getPropertyValue(property)}`);
      };
      const hint = look(".d-select__type-hint");

      await click(dSelect().optionElement(2));
      assert.dom(".d-select__limit").exists("the pick reached the maximum");
      assert.deepEqual(
        look(".d-select__limit"),
        hint,
        "both lines share one look"
      );
    });

    test("a field that outgrows the panel's cap shrinks the held list area", async function (assert) {
      const held = tracked([1]);
      const onChange = (value) => (held.value = value);
      const { answers, load } = waitingAfterFirst();
      await render(
        <template>
          <DSelect
            @load={{load}}
            @loadContext={{hash held=held.value}}
            @maximum={{2}}
            @multiple={{true}}
            @onChange={{onChange}}
            @resolveValues={{resolveValues}}
            @value={{held.value}}
          />
        </template>
      );
      await click("[role='combobox']");
      await settledWhileLoading();
      const listHeight = find(LIST).offsetHeight;
      const cap = find(PANEL).offsetHeight;
      themeStyle = document.createElement("style");
      themeStyle.textContent = `#ember-testing .d-select__panel { max-height: ${cap}px; }`;
      document.head.append(themeStyle);

      click(dSelect().optionElement(2));
      await dSelect().waitForLoadingList();
      await settledWhileLoading();
      assert.dom(".d-select__limit").exists("the field grew by a limit line");
      assert.true(
        find(PANEL).offsetHeight <= cap + 1,
        "the panel stays within its cap"
      );
      assert.true(
        find(LOADING).offsetHeight < listHeight - 1,
        "the held list gives up the room the field took"
      );

      answers.forEach((answer) => answer.resolve(MANY));
      await settled();
    });

    test("a capped list holds its narrowing line's room too", async function (assert) {
      const answer = pendingAnswer();
      const load = (filter) =>
        filter ? answer.promise : { options: MANY.slice(0, 3), total: 30 };
      await render(
        <template>
          <DSelect @load={{load}} @maxLoaded={{3}} @variant="typeahead" />
        </template>
      );
      await click("[role='combobox']");
      await settledWhileLoading();
      assert.dom(".d-select__narrow").exists("the list is capped");
      const area =
        find(LIST).offsetHeight + find(".d-select__narrow").offsetHeight;

      await dSelect().search("g", { settle: false });
      await dSelect().waitForLoadingList();
      await settledWhileLoading();
      assert.true(
        near(find(LOADING).offsetHeight, area),
        `the bars take the list and its narrowing line (${area}px, now ${find(LOADING).offsetHeight}px)`
      );

      answer.resolve({ options: MANY.slice(0, 3), total: 30 });
      await settled();
    });

    test("a reload that starts while the panel eases never holds the squeezed list", async function (assert) {
      slowMotion();
      const answer = pendingAnswer();
      const load = (filter) => {
        if (filter === "g") {
          return answer.promise;
        }
        return filter ? [] : MANY;
      };
      await render(
        <template><DSelect @load={{load}} @variant="typeahead" /></template>
      );
      await click("[role='combobox']");
      await dSelect().search("zzz");
      await finishEase();

      await dSelect().search("");
      assert.dom(PANEL).hasClass("--sizing", "the panel eases open");
      await dSelect().search("g", { settle: false });
      await dSelect().waitForLoadingList();
      await settledWhileLoading();
      assert
        .dom(PANEL)
        .doesNotHaveClass(
          "--holding-list",
          "the list's height during the ease is not held"
        );

      answer.resolve(MANY);
      await settled();
      await finishEase();
    });

    test("a pick holds the list at the height it took while the panel eased", async function (assert) {
      slowMotion();
      const held = tracked([]);
      const onChange = (value) => (held.value = value);
      // Too few to scroll, so the list keeps its width when the ease ends. Only the pick waits.
      const few = MANY.slice(0, 5);
      const load = (filter) =>
        held.value.length
          ? pendingAnswer().promise
          : few.filter((gizmo) => gizmo.name.startsWith(filter));
      await render(
        <template>
          <DSelect
            @load={{load}}
            @loadContext={{hash held=held.value}}
            @multiple={{true}}
            @onChange={{onChange}}
            @resolveValues={{resolveValues}}
            @value={{held.value}}
          />
        </template>
      );
      await click("[role='combobox']");
      await dSelect().search("Gizmo 1");
      assert.dom(PANEL).hasClass("--sizing", "the panel eases");
      // Rows can take their measured height while the panel eases, as on a phone.
      findAll(`${LIST} .d-select__option`).forEach((row) => {
        row.style.height = "24px";
      });
      await settledWhileLoading();
      finishTransitions(find(PANEL));
      await settledWhileLoading();
      await finishEase();
      await settledWhileLoading();
      const listHeight = find(LIST).offsetHeight;

      click(dSelect().optionElement(1));
      await dSelect().waitForLoadingList();
      await settledWhileLoading();
      await finishEase();
      assert.dom(PANEL).hasClass("--holding-list", "the list area is held");
      assert.true(
        near(find(LOADING).offsetHeight, listHeight),
        `the bars keep the list's height after the ease (${listHeight}px, now ${find(LOADING).offsetHeight}px)`
      );
    });

    test("results that land while the field's change eases turn the ease, without finishing it first", async function (assert) {
      slowMotion();
      wrapLimitLine();
      const held = tracked([1]);
      const onChange = (value) => (held.value = value);
      const { answers, load } = waitingAfterFirst();
      await render(
        <template>
          <DSelect
            @load={{load}}
            @loadContext={{hash held=held.value}}
            @maximum={{2}}
            @multiple={{true}}
            @onChange={{onChange}}
            @resolveValues={{resolveValues}}
            @texts={{hash typeHint=HINT}}
            @value={{held.value}}
          />
        </template>
      );
      await click("[role='combobox']");
      await finishEase();

      // The limit line takes the hint's place and is taller, so the panel eases up.
      click(dSelect().optionElement(2));
      await dSelect().waitForLoadingList();
      await settledWhileLoading();
      assert.dom(PANEL).hasClass("--sizing", "the limit line eases the panel");
      const [before] = heightTransition().effect.getKeyframes();

      answers[0].resolve(MANY.slice(0, 2));
      await settled();
      await settledWhileLoading();
      const [from, to] = heightTransition().effect.getKeyframes();
      assert.true(
        Math.abs(parseFloat(from.height) - parseFloat(before.height)) <= 2,
        `the turn starts where the panel was (${before.height}, from ${from.height})`
      );

      finishTransitions(find(PANEL));
      await settledWhileLoading();
      assert.strictEqual(
        heightTransition(),
        undefined,
        "no second ease follows to correct the first"
      );
      assert.true(
        near(find(PANEL).offsetHeight, parseFloat(to.height)),
        `the ease ends at the results' height (${to.height}, now ${find(PANEL).offsetHeight}px)`
      );
    });

    test("a skeleton taller than the list's cap is clipped, with no scrollbar", async function (assert) {
      const answer = pendingAnswer();
      const load = () => answer.promise;
      await render(<template><DSelect @load={{load}} /></template>);

      const opening = click("[role='combobox']");
      await dSelect().waitForLoadingList();
      const list = find(LOADING);
      assert.true(
        list.scrollHeight > list.clientHeight,
        "the bars overflow the list's cap"
      );
      assert.strictEqual(
        list.offsetWidth - list.clientWidth,
        0,
        "no scrollbar takes the bars' room"
      );
      answer.resolve(MANY);
      await opening;
    });

    test("a set count sizes only the first load, and a reload mirrors the rows it replaces", async function (assert) {
      const answers = [];
      const load = () => {
        const answer = pendingAnswer();
        answers.push(answer);
        return answer.promise;
      };
      await render(
        <template><DSelect @load={{load}} @skeletonCount={{2}} /></template>
      );

      const opening = click("[role='combobox']");
      await waitFor(".d-select__skeleton");
      assert.strictEqual(
        findAll(".d-select__skeleton").length,
        2,
        "the first load draws the set count"
      );
      answers.at(-1).resolve(MANY.slice(0, 5));
      await opening;

      await dSelect().search("g", { settle: false });
      await dSelect().waitForLoadingList();
      assert.strictEqual(
        findAll(".d-select__skeleton").length,
        5,
        "a reload draws as many bars as the rows it replaces"
      );
      assert
        .dom(".d-select__skeleton-filler")
        .exists("and can fill the list area it holds");
      answers.forEach((answer) => answer.resolve(MANY));
      await settled();
    });

    test("call sites that draw their own skeleton get no filler bars", async function (assert) {
      const answers = [];
      const load = (filter) => {
        if (!filter) {
          return MANY;
        }
        const answer = pendingAnswer();
        answers.push(answer);
        return answer.promise;
      };
      await render(
        <template>
          <DSelect class="drawn" @load={{load}}>
            <:skeleton><span class="own-bar">Loading</span></:skeleton>
          </DSelect>
        </template>
      );

      await dSelect(".drawn").open();
      await settledWhileLoading();
      await dSelect(".drawn").search("g", { settle: false });
      await dSelect(".drawn").waitForLoadingList();
      await settledWhileLoading();
      assert
        .dom(".d-select__skeleton-filler")
        .doesNotExist("a drawn skeleton gets no fillers");
      assert
        .dom(".d-select__skeleton")
        .hasAttribute("role", "presentation")
        .doesNotHaveAttribute(
          "aria-hidden",
          "the call site's own content stays exposed"
        );
      answers.forEach((answer) => answer.resolve(MANY));
      await settled();
    });
  }
);
