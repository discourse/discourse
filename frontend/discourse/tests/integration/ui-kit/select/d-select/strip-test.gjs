import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import {
  click,
  fillIn,
  find,
  findAll,
  focus,
  render,
  settled,
  triggerKeyEvent,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { forceMobile } from "discourse/lib/mobile";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import {
  Host,
  ITEMS,
  optionWithText,
} from "discourse/tests/helpers/ui-kit/select/d-select-hosts";
import {
  finishExits,
  normalMotion,
  slowMotion,
} from "discourse/tests/helpers/ui-kit/select/d-select-motion";
import DSelect from "discourse/ui-kit/select/d-select";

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
  "Integration | ui-kit | select | DSelect | selection strip details",
  function (hooks) {
    setupRenderingTest(hooks);

    test("pressing a chip's remove button removes it once and focuses the input", async function (assert) {
      forceMobile();
      await render(
        <template>
          <SupplementalStripHost @options={{ITEMS}} @value={{array 1 2 3}} />
        </template>
      );
      await click(".d-select__trigger");
      const buttons = findAll(".d-select__panel .d-select__chip-remove");
      buttons[2].focus();
      for (const key of ["Enter", " "]) {
        const event = new KeyboardEvent("keydown", {
          key,
          bubbles: true,
          cancelable: true,
        });
        buttons[2].dispatchEvent(event);
        await settled();
        assert.false(
          event.defaultPrevented,
          `${key === " " ? "Space" : key} is left to the button's native activation`
        );
      }
      assert
        .dom(".d-select__panel .d-select__chip-remove")
        .exists({ count: 3 }, "the keydown alone removes nothing");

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
        getComputedStyle(option, "::after").outlineStyle,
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
        getComputedStyle(find(".d-select__option.--active"), "::after")
          .outlineStyle,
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
/**
 * A controlled multi host for compact and overflow tests. `@server` loads from the server, and
 * `@resolver` does too while resolving held ids through its `resolveValues`.
 */
class CompactHost extends Component {
  @tracked value = this.args.value ?? [];

  get serverBacked() {
    return this.args.server || this.args.resolver;
  }

  get items() {
    return this.serverBacked ? undefined : ITEMS;
  }

  get load() {
    return this.serverBacked ? serverLoad : undefined;
  }

  get resolveValues() {
    return (
      this.args.resolver?.resolveValues ??
      (this.args.server ? serverResolve : undefined)
    );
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
  "Integration | ui-kit | select | DSelect | display-only chips",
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
/** A batch resolver that answers when released, honours its abort signal, and counts its calls. */
function heldResolver() {
  const calls = [];
  const answers = [];
  const resolveValues = (values, { signal } = {}) => {
    calls.push(values);
    return new Promise((resolve, reject) => {
      answers.push(() =>
        resolve(ITEMS.filter((item) => values.includes(item.id)))
      );
      signal?.addEventListener("abort", () => reject(signal.reason));
    });
  };
  /** Waits for the first request, then answers every request so far. */
  const release = async () => {
    await waitUntil(() => calls.length > 0);
    answers.splice(0).forEach((answer) => answer());
  };
  return { calls, release, resolveValues };
}
module(
  "Integration | ui-kit | select | DSelect | held-label resolution",
  function (hooks) {
    setupRenderingTest(hooks);

    for (const surface of ["mobile", "button"]) {
      test(`held-label resolution: a ${surface} trigger resolves its held ids once`, async function (assert) {
        if (surface === "mobile") {
          forceMobile();
        }
        const resolver = heldResolver();
        const variant = surface === "button" ? "button" : undefined;

        const rendering = render(
          <template>
            <CompactHost
              @resolver={{resolver}}
              @value={{array 1 2 999}}
              @variant={{variant}}
            />
          </template>
        );
        await resolver.release();
        await rendering;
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
      const resolver = heldResolver();

      const rendering = render(
        <template>
          <CompactHost
            @maxVisibleChips={{1}}
            @resolver={{resolver}}
            @value={{array 1 2 3}}
            @variant="button"
          />
        </template>
      );
      await resolver.release();
      await rendering;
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

    test("held-label resolution: opening the panel while chips resolve adds no request and draws no spinner", async function (assert) {
      const resolver = heldResolver();

      const rendering = render(
        <template>
          <CompactHost
            @resolver={{resolver}}
            @value={{array 1 2}}
            @variant="button"
          />
        </template>
      );
      await waitFor(TRIGGER);
      assert
        .dom(".spinner")
        .doesNotExist("the hidden held-labels list draws no loading spinner");
      const opening = click(TRIGGER);
      await waitFor(".d-select__panel .d-select__chips");
      await resolver.release();
      await Promise.all([rendering, opening]);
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
  "Integration | ui-kit | select | DSelect | compact and overflow",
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

    test("overflow shows N chips and the rest as +K, and a local button list relies on the checked list", async function (assert) {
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

    test("the desktop typeahead compacts, lists held items in its panel, and keeps typing when the strip is pressed", async function (assert) {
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

      await click(".d-select__strip");
      assert.strictEqual(
        document.activeElement,
        find("[role='combobox']"),
        "pressing the strip itself keeps focus in the search field"
      );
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

      const dropped = [];
      const strip = find(".d-select__strip");
      strip.addEventListener("focusout", (event) =>
        dropped.push(event.relatedTarget)
      );
      await triggerKeyEvent(document.activeElement, "keydown", "Delete");
      assert.true(
        nameOf(document.activeElement).startsWith("Apple"),
        "removing it moves focus to its neighbour"
      );
      assert.false(
        dropped.includes(null),
        "focus never falls to the page on the way"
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

    test("with motion on, a pick made while other items exit scrolls the strip to the pick", async function (assert) {
      slowMotion();
      try {
        const items = Array.from({ length: 14 }, (_, index) => ({
          id: index + 1,
          name: `A fairly long held item name ${index + 1}`,
        }));
        const picked = tracked(items.slice(0, 12).map((item) => item.id));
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

        // The pick follows the removals while the removed items are still exiting.
        for (const value of [1, 2, 3]) {
          await click(
            `.d-select__strip-item[data-value='${value}'] .d-select__strip-remove`
          );
        }
        strip.scrollTop = 0;
        await click("[role='option'][data-value='13']");

        assert
          .dom(".d-select__strip-item.--exiting")
          .exists({ count: 3 }, "the removed items are still exiting");
        const box = strip.getBoundingClientRect();
        const chip = find(
          ".d-select__strip-item[data-value='13']"
        ).getBoundingClientRect();
        assert.true(chip.top >= box.top - 0.5, "the pick's top is in view");
        assert.true(
          chip.bottom <= box.bottom + 0.5,
          "the pick's bottom is in view"
        );
      } finally {
        normalMotion();
      }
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
function stripButton(value) {
  return find(
    `.d-select__strip-item[data-value='${value}'] .d-select__strip-remove`
  );
}
module(
  "Integration | ui-kit | select | DSelect | locked values in the strip and static root",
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

    test("with motion on, a removed strip item stays out of reach of keys and assistive technology until its exit ends", async function (assert) {
      slowMotion();
      try {
        await renderLocked({ value: [1, 2, 3], locked: [] });
        await click("[role='combobox']");
        await click(stripButton(2));

        assert
          .dom(".d-select__strip-item:not(.--exiting)")
          .exists({ count: 2 }, "two items are held");
        const exiting = find(".d-select__strip-item.--exiting");
        assert
          .dom(exiting)
          .hasAttribute("data-value", "2", "the removed item is exiting");
        assert.true(exiting.inert, "nothing in it can be reached");
        assert
          .dom("[id]", exiting)
          .doesNotExist("it has no ids that a held item could share");
        assert
          .dom(exiting)
          .hasAttribute("aria-hidden", "true", "and it is not announced");
        assert.true(
          nameOf(stripButton(3)).startsWith("Cherry pie"),
          "the next item is still named after its own label"
        );

        stripButton(1).focus();
        await triggerKeyEvent(stripButton(1), "keydown", "ArrowRight");
        assert.strictEqual(
          document.activeElement,
          stripButton(3),
          "arrow keys pass over it"
        );

        await finishExits();
        assert
          .dom(".d-select__strip-item")
          .exists({ count: 2 }, "then it is gone");
      } finally {
        normalMotion();
      }
    });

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
