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
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { forceMobile } from "discourse/lib/mobile";
import { capabilities } from "discourse/services/capabilities";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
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
      const search = find(".d-select__panel input[type='search']");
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
  "Integration | ui-kit | select | DSelect | panel field",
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
      const search = find(`${PANEL} input[type='search']`);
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
      const before = find(PANEL).offsetHeight;

      await fillIn("[role='combobox']", "zzz");
      assert.dom(".d-select__empty").exists("the list gave way to a message");
      const [from, to] = heightTransition().effect.getKeyframes();

      assert.strictEqual(
        from.height,
        `${before}px`,
        "it starts at the old height"
      );
      assert.dom(PANEL).hasClass("--sizing", "the panel clips while it eases");
      assert
        .dom(PANEL)
        .doesNotHaveClass("--sizing-gutter", "no list will scroll afterwards");

      await finishEase();
      assert.strictEqual(
        to.height,
        `${find(PANEL).offsetHeight}px`,
        "it ends at the content's own height"
      );
      assert.strictEqual(
        find(PANEL).style.height,
        "",
        "the panel takes its own height again"
      );
    });

    test("skeleton rows keep the panel's height, and the results ease it once", async function (assert) {
      slowMotion();
      const answer = Promise.withResolvers();
      const load = (filter) => (filter ? answer.promise : MANY);
      await render(
        <template><DSelect @load={{load}} @variant="typeahead" /></template>
      );
      await click("[role='combobox']");
      const before = find(PANEL).offsetHeight;

      // Don't settle: the panel is measured while skeleton rows stand in for the results.
      await dSelect().search("g", { settle: false });
      await waitUntil(() => find(".d-select__skeleton"), { timeout: 1000 });
      await new Promise((resolve) => requestAnimationFrame(resolve));
      await new Promise((resolve) => requestAnimationFrame(resolve));

      assert.strictEqual(
        find(PANEL).offsetHeight,
        before,
        "the skeleton keeps the height the results had"
      );
      assert.strictEqual(
        heightTransition(),
        undefined,
        "nothing eases while the skeleton stands in"
      );

      answer.resolve(MANY.slice(0, 2));
      await settled();
      const [from] = heightTransition().effect.getKeyframes();
      assert.strictEqual(
        from.height,
        `${before}px`,
        "the results ease from the height the panel kept"
      );
      await finishEase();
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
      await new Promise((resolve) => requestAnimationFrame(resolve));
      assert.dom(PANEL).doesNotHaveClass("--sizing", "nothing is clipped");
      assert.strictEqual(
        find(PANEL).style.height,
        "",
        "the panel takes its new height"
      );

      await fillIn("[role='combobox']", "");
      await new Promise((resolve) => requestAnimationFrame(resolve));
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
        await new Promise((resolve) => requestAnimationFrame(resolve));
        await new Promise((resolve) => requestAnimationFrame(resolve));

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
