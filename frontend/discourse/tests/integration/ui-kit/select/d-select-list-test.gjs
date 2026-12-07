import { tracked } from "@glimmer/tracking";
import { registerDestructor } from "@ember/destroyable";
import { concat, hash } from "@ember/helper";
import {
  blur,
  click,
  fillIn,
  find,
  findAll,
  focus,
  getRootElement,
  render,
  settled,
  triggerEvent,
  triggerKeyEvent,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import DMenu from "discourse/float-kit/components/d-menu";
import { forceMobile } from "discourse/lib/mobile";
import { withPluginApi } from "discourse/lib/plugin-api";
import { capabilities } from "discourse/services/capabilities";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/d-select-helper";
import { setupLegacyBridgeCallbacks } from "discourse/tests/helpers/legacy-bridge-helpers";
import { settledAfterFrame } from "discourse/tests/helpers/qunit-helpers";
import {
  disableVirtualization,
  enableVirtualization,
} from "discourse/ui-kit/-internals/windowing/virtualizer";
import DSelectList from "discourse/ui-kit/select/d-select-list";
import { selectOption } from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";

const FRUIT = [
  { id: 1, name: "Apple" },
  { id: 2, name: "Banana" },
  { id: 3, name: "Cherry" },
  { id: 4, name: "Date" },
];

/** An async source over a fixed list that records each query it receives. */
function fruitLoader(calls = []) {
  return async (filter) => {
    calls.push(filter);
    const query = (filter ?? "").toLowerCase();
    return FRUIT.filter((item) => item.name.toLowerCase().includes(query));
  };
}

/**
 * A source that answers at once until `hold()`, then waits for `release()`. A held request keeps
 * a test waiter open, so while one is pending the test must not await a settling helper.
 */
function gatedLoader() {
  const pending = [];
  let holding = false;
  const answer = (filter) =>
    FRUIT.filter((item) =>
      item.name.toLowerCase().includes((filter ?? "").toLowerCase())
    );
  const load = async (filter) => {
    if (!holding) {
      return answer(filter);
    }
    return new Promise((resolve) =>
      pending.push(() => resolve(answer(filter)))
    );
  };
  return {
    load,
    hold: () => (holding = true),
    release: () => {
      holding = false;
      pending.splice(0).forEach((fn) => fn());
    },
  };
}

/** Moves focus without waiting for settledness, for use while a request is held open. */
function moveFocusNow(to) {
  const from = document.activeElement;
  from?.dispatchEvent(new FocusEvent("blur", { relatedTarget: to }));
  from?.dispatchEvent(
    new FocusEvent("focusout", { bubbles: true, relatedTarget: to })
  );
  to.focus();
  to.dispatchEvent(new FocusEvent("focus", { relatedTarget: from }));
  to.dispatchEvent(
    new FocusEvent("focusin", { bubbles: true, relatedTarget: from })
  );
}

/** Runs a helper and returns the event a window listener saw after every handler ran. */
async function dispatched(eventType, trigger) {
  let seen;
  const record = (event) => (seen = event);
  window.addEventListener(eventType, record);
  try {
    await trigger();
  } finally {
    window.removeEventListener(eventType, record);
  }
  return seen;
}

function root(selector = ".d-select.--list") {
  return find(selector);
}

function input(scope = ".d-select.--list") {
  return find(`${scope} input.d-select__filter`);
}

function listbox(scope = ".d-select.--list") {
  return find(`${scope} [role="listbox"]`);
}

function rows(scope = ".d-select.--list") {
  return findAll(`${scope} [role="option"]`);
}

function rowNames(scope) {
  return rows(scope).map((row) => row.textContent.trim());
}

function activeRow(scope = ".d-select.--list") {
  return find(`${scope} [role="option"].--active`);
}

function chips(scope = ".d-select.--list") {
  return findAll(`${scope} .d-select__chips .d-select__chip`);
}

function chipButtons(scope = ".d-select.--list") {
  return findAll(`${scope} .d-select__chips .d-select__chip-remove`);
}

async function type(text, scope) {
  await fillIn(input(scope), text);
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

module("Integration | ui-kit | select | DSelectList", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.a11y = this.owner.lookup("service:a11y");
    this.announce = sinon.spy(this.a11y, "announce");
  });

  module("structure", function () {
    test("DSelectList renders in place with no trigger and no popup", async function (assert) {
      const held = tracked([]);
      const setHeld = (next) => (held.value = next);
      const load = fruitLoader();
      await render(
        <template>
          <DSelectList
            @load={{load}}
            @onChange={{setHeld}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          />
        </template>
      );

      assert.dom(".d-select.--list").exists("the list root renders");
      assert.dom(".d-select__trigger").doesNotExist("there is no trigger");
      assert.dom(".d-select__content").doesNotExist("there is no popup");
      assert
        .dom(root())
        .doesNotHaveAttribute("role", "the root has no role")
        .doesNotHaveAttribute("tabindex", "the root is not a tab stop");
      assert.dom(input()).hasAttribute("aria-autocomplete", "list");
      assert
        .dom(input())
        .hasAria("label", "Fruit", "the search is named by the label");
      assert.notStrictEqual(
        document.activeElement,
        input(),
        "nothing is focused after render"
      );
    });

    test("DSelectList's :empty block receives the list state", async function (assert) {
      await render(
        <template>
          <DSelectList @options={{FRUIT}} @texts={{hash ariaLabel="Fruit"}}>
            <:empty as |state|>
              <span class="custom-empty">No match for {{state.query}}</span>
            </:empty>
          </DSelectList>
        </template>
      );

      await type("zzzz");

      assert
        .dom(".custom-empty")
        .hasText("No match for zzzz", "the block reads the search it is for");
    });

    test("DSelectList keeps its list out of the tab order", async function (assert) {
      const held = tracked([]);
      const setHeld = (next) => (held.value = next);
      const load = fruitLoader();
      await render(
        <template>
          <DSelectList
            @load={{load}}
            @onChange={{setHeld}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          />
        </template>
      );

      assert.dom(listbox()).hasAttribute("tabindex", "-1");
    });

    test("DSelectList ties aria-controls to a rendered listbox without disclosure semantics", async function (assert) {
      const held = tracked([]);
      const setHeld = (next) => (held.value = next);
      const load = fruitLoader();
      await render(
        <template>
          <DSelectList
            @load={{load}}
            @onChange={{setHeld}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          />
        </template>
      );

      assert
        .dom(input())
        .doesNotHaveAria("expanded", "search fields have no disclosure state");
      assert
        .dom(input())
        .hasAria("controls", listbox().id, "controls the rendered listbox");

      await type("zzz");

      assert.dom(listbox()).doesNotExist("no rows, no listbox");
      assert
        .dom(input())
        .doesNotHaveAria("controls", "no reference to a missing listbox");
      assert
        .dom(input())
        .doesNotHaveAria("expanded", "true", "not expanded without a listbox");
    });

    test("DSelectList stays in place when the mobile modal would apply", async function (assert) {
      forceMobile();
      const held = tracked([]);
      const setHeld = (next) => (held.value = next);
      const load = fruitLoader();
      await render(
        <template>
          <DSelectList
            @load={{load}}
            @onChange={{setHeld}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          />
        </template>
      );

      assert.dom(".d-modal").doesNotExist("no modal");
      assert.dom(".d-select.--list [role='listbox']").exists("list in place");
    });

    test("DSelectList says what typing is for when it takes focus", async function (assert) {
      const createOption = (filter) => ({ id: `new:${filter}`, name: filter });
      await render(
        <template>
          <DSelectList
            @allowCreate={{true}}
            @createOption={{createOption}}
            @options={{FRUIT}}
            @texts={{hash ariaLabel="Fruit"}}
          />
        </template>
      );
      const hint = i18n("d_select.search_or_add");
      assert.dom(".d-select__type-hint").hasText(hint, "the hint is shown");
      assert.false(
        this.announce.calledWith(hint),
        "nothing is spoken before the list has focus"
      );

      await focus(input());
      await waitUntil(() => this.announce.calledWith(hint), {
        timeout: 1000,
      }).catch(() => {});

      assert.true(this.announce.calledWith(hint), "focus speaks the hint");

      await blur(input());
      await focus(input());
      await waitUntil(
        () =>
          this.announce.getCalls().filter(({ args }) => args[0] === hint)
            .length === 2,
        { timeout: 1000 }
      ).catch(() => {});
      assert.strictEqual(
        this.announce.getCalls().filter(({ args }) => args[0] === hint).length,
        2,
        "each time focus comes back"
      );
    });

    test("DSelectList tells the item block which row is the create row", async function (assert) {
      const createOption = (filter) => ({ id: `new:${filter}`, name: filter });
      await render(
        <template>
          <DSelectList
            @allowCreate={{true}}
            @createOption={{createOption}}
            @options={{FRUIT}}
            @texts={{hash ariaLabel="Fruit"}}
          >
            <:option as |option|>
              {{~if
                option.create
                (concat "Create " option.record.name)
                option.record.name
              ~}}
            </:option>
          </DSelectList>
        </template>
      );
      await type("an");

      assert
        .dom(".d-select.--list [role='option'].--create")
        .hasText("Create an", "the create row knows it is one");
      assert
        .dom(".d-select.--list [role='option'][data-value='2']")
        .hasText("Banana", "a record row is not the create row");
    });

    test("DSelectList without windowing tells the item block which row is the create row", async function (assert) {
      const createOption = (filter) => ({ id: `new:${filter}`, name: filter });
      await render(
        <template>
          <DSelectList
            @allowCreate={{true}}
            @createOption={{createOption}}
            @options={{FRUIT}}
            @texts={{hash ariaLabel="Fruit"}}
            @virtualized={{false}}
          >
            <:option as |option|>
              {{~if
                option.create
                (concat "Create " option.record.name)
                option.record.name
              ~}}
            </:option>
          </DSelectList>
        </template>
      );
      await type("an");

      assert
        .dom(".d-select.--list [role='option'].--create")
        .hasText("Create an", "the create row knows it is one");
      assert
        .dom(".d-select.--list [role='option'][data-value='2']")
        .hasText("Banana", "a record row is not the create row");
    });

    test("DSelectList shows held values on the root", async function (assert) {
      const held = tracked([1, 3]);
      const setHeld = (next) => (held.value = next);
      await render(
        <template>
          <DSelectList
            @onChange={{setHeld}}
            @options={{FRUIT}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          />
        </template>
      );

      assert.dom(root()).hasAttribute("data-value", "1,3");
      assert.dom(root()).hasAttribute("data-name", "Apple,Cherry");
    });
  });

  module("keyboard and selection", function () {
    test("a multi DSelectList activates a row only with focus and a query", async function (assert) {
      const held = tracked([]);
      const setHeld = (next) => (held.value = next);
      const load = fruitLoader();
      await render(
        <template>
          <DSelectList
            @load={{load}}
            @onChange={{setHeld}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          />
        </template>
      );

      assert.strictEqual(activeRow(), null, "nothing active at rest");
      await focus(input());
      assert.strictEqual(activeRow(), null, "nothing active without a query");
      await type("an");
      assert.dom(activeRow()).hasText("Banana", "the first match is active");
      assert
        .dom(input())
        .hasAria("activedescendant", activeRow().id, "the input points at it");
    });

    test("DSelectList selects with the arrow keys and Enter, and clears the query", async function (assert) {
      const held = tracked([]);
      const setHeld = (next) => (held.value = next);
      const load = fruitLoader();
      await render(
        <template>
          <DSelectList
            @load={{load}}
            @onChange={{setHeld}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          />
        </template>
      );

      await focus(input());
      await type("a");
      await triggerKeyEvent(input(), "keydown", "ArrowDown");
      await triggerKeyEvent(input(), "keydown", "Enter");

      assert.deepEqual(held.value, [2], "the second match was selected");
      assert.dom(input()).hasValue("", "an add clears the query");
      assert.strictEqual(
        document.activeElement,
        input(),
        "focus stays in the search"
      );
    });

    test("DSelectList keeps Enter on a disabled row from submitting a form", async function (assert) {
      const options = [selectOption(FRUIT[1], { disabled: true }), FRUIT[0]];
      const onChange = sinon.spy();
      await render(
        <template>
          <DSelectList
            @onChange={{onChange}}
            @options={{options}}
            @texts={{hash ariaLabel="Fruit"}}
          />
        </template>
      );

      await focus(input());
      await type("a");
      await triggerKeyEvent(input(), "keydown", "ArrowUp");
      assert.dom(activeRow()).hasText("Banana", "the disabled match is active");
      const enter = new KeyboardEvent("keydown", {
        key: "Enter",
        bubbles: true,
        cancelable: true,
      });
      input().dispatchEvent(enter);
      await settled();

      assert.true(enter.defaultPrevented, "Enter submits no form");
      assert.false(onChange.called, "the disabled row is not picked");
    });

    test("DSelectList accepts mixed options and emits records", async function (assert) {
      const apple = { id: "apple", name: "Apple" };
      const pear = { id: "pear", name: "Pear" };
      const options = [apple, selectOption(pear)];
      const held = tracked([]);
      const changes = [];
      const seen = new Map();
      const label = (option, config) => {
        seen.set(option.record.id, [option.record, config, option]);
        return option.label;
      };
      const onChange = (value, records) => {
        changes.push([value, records]);
        held.value = value;
      };

      await render(
        <template>
          <DSelectList
            @onChange={{onChange}}
            @options={{options}}
            @value={{held.value}}
            @virtualized={{false}}
          >
            <:option as |option config|><span
                class="fixture__list-option"
              >{{label option config}}</span></:option>
          </DSelectList>
        </template>
      );

      assert
        .dom(".fixture__list-option")
        .exists(
          { count: options.length },
          "the list uses the renamed option block too"
        );
      assert.strictEqual(
        seen.get(pear.id)?.[0],
        pear,
        "the list block yields a record"
      );
      assert.strictEqual(
        seen.get(pear.id)?.[2].label,
        pear.name,
        "the list block yields the resolved option"
      );
      await dSelect().select(pear.id);
      assert.deepEqual(
        changes[0][0],
        [pear.id],
        "the persistent list emits values"
      );
      assert.strictEqual(
        changes[0][1][0],
        pear,
        "the persistent list emits records"
      );
    });
  });

  module("panel field", function () {
    /** A list holding Apple and Banana, with a button after it to receive focus. */
    async function renderHeld(held, extra = {}) {
      const setHeld = (next) => (held.value = next);
      await render(
        <template>
          <div dir={{extra.dir}}>
            <DSelectList
              @disabled={{extra.disabled}}
              @lockedValues={{extra.lockedValues}}
              @onChange={{setHeld}}
              @options={{FRUIT}}
              @readonly={{extra.readonly}}
              @texts={{hash ariaLabel="Fruit"}}
              @value={{held.value}}
            />
          </div>
          <button class="after-list" type="button">After</button>
        </template>
      );
    }

    test("panel field: held chips sit inside the search field and there is no strip", async function (assert) {
      const held = tracked([1, 2]);
      await renderHeld(held);

      assert.dom(".d-select__strip").doesNotExist("no separate strip");
      assert.deepEqual(
        chips().map((chip) => chip.dataset.name),
        ["Apple", "Banana"],
        "the field holds one chip per held item, in order"
      );
      const field = find(".d-select.--list .d-select__chips");
      assert.true(
        field.contains(input()),
        "the search input is part of the same field as the chips"
      );
      assert
        .dom(".d-select.--list .d-select__chip-list")
        .hasAria("label", "Selected items", "the chips are a labelled list");
      assert
        .dom(".d-select.--list input[role='combobox']")
        .doesNotExist("no combobox input remains in the list");
      assert.true(
        chipButtons().every((button) => button.tabIndex === -1),
        "chips are not Tab stops; the input is the field's only stop"
      );
    });

    test("panel field: the search input is a search field driving the listbox", async function (assert) {
      const held = tracked([]);
      await renderHeld(held);

      assert
        .dom(input())
        .hasAttribute("type", "search")
        .doesNotHaveAttribute("role", "a search field carries no explicit role")
        .hasAria("autocomplete", "list")
        .hasAria("controls", listbox().id)
        .hasAria("label", "Fruit");

      await focus(input());
      await type("an");
      assert
        .dom(input())
        .hasAria(
          "activedescendant",
          activeRow().id,
          "the input drives the list"
        );
    });

    test("panel field: ArrowLeft at the start of the input enters the chips and ArrowRight returns", async function (assert) {
      const held = tracked([1, 2]);
      await renderHeld(held);

      await focus(input());
      await triggerKeyEvent(input(), "keydown", "ArrowLeft");
      assert.strictEqual(
        document.activeElement,
        chipButtons()[1],
        "ArrowLeft reaches the last chip"
      );
      await triggerKeyEvent(document.activeElement, "keydown", "ArrowLeft");
      assert.strictEqual(
        document.activeElement,
        chipButtons()[0],
        "ArrowLeft moves to the previous chip"
      );
      await triggerKeyEvent(document.activeElement, "keydown", "ArrowRight");
      await triggerKeyEvent(document.activeElement, "keydown", "ArrowRight");
      assert.strictEqual(
        document.activeElement,
        input(),
        "ArrowRight past the last chip returns to the input"
      );
    });

    test("panel field: ArrowLeft with text before the caret stays in the input", async function (assert) {
      const held = tracked([1, 2]);
      await renderHeld(held);

      await focus(input());
      await type("ap");
      const left = await dispatched("keydown", () =>
        triggerKeyEvent(input(), "keydown", "ArrowLeft")
      );
      assert.false(left?.defaultPrevented, "the caret moves");
      assert.strictEqual(document.activeElement, input(), "focus stays");
    });

    test("panel field: in a right-to-left page ArrowRight enters the chips", async function (assert) {
      const held = tracked([1, 2]);
      await renderHeld(held, { dir: "rtl" });

      await focus(input());
      await triggerKeyEvent(input(), "keydown", "ArrowLeft");
      assert.strictEqual(
        document.activeElement,
        input(),
        "ArrowLeft is the next key in RTL and stays in the input"
      );
      await triggerKeyEvent(input(), "keydown", "ArrowRight");
      assert.strictEqual(
        document.activeElement,
        chipButtons()[1],
        "ArrowRight reaches the last chip"
      );
    });

    test("panel field: Backspace on an empty query removes the last held item and says so", async function (assert) {
      const held = tracked([1, 2]);
      await renderHeld(held);

      await focus(input());
      await triggerKeyEvent(input(), "keydown", "Backspace");
      assert.deepEqual(held.value, [1], "the last held item is removed");
      assert.strictEqual(document.activeElement, input(), "focus stays");
      assert.true(
        this.announce.calledWithMatch(sinon.match("Removed Banana")),
        "the removal is announced"
      );

      await type("a");
      await triggerKeyEvent(input(), "keydown", "Backspace");
      assert.deepEqual(
        held.value,
        [1],
        "Backspace with a query edits the text"
      );
    });

    test("panel field: Backspace on an empty query focuses a locked last chip instead of removing it", async function (assert) {
      const held = tracked([2, 1]);
      await renderHeld(held, { lockedValues: [1] });

      await focus(input());
      await triggerKeyEvent(input(), "keydown", "Backspace");
      assert.deepEqual(held.value, [2, 1], "nothing was removed");
      assert.strictEqual(
        document.activeElement,
        chipButtons()[1],
        "focus moves to the locked chip"
      );
      assert
        .dom(chipButtons()[1])
        .hasAttribute("aria-disabled", "true", "the chip is locked");
    });

    test("panel field: Delete on a chip removes it and focuses the previous chip", async function (assert) {
      const held = tracked([1, 2, 3]);
      await renderHeld(held);

      await focus(chipButtons()[2]);
      await triggerKeyEvent(document.activeElement, "keydown", "Delete");
      assert.deepEqual(held.value, [1, 2]);
      assert.strictEqual(
        document.activeElement,
        chipButtons()[1],
        "focus lands on the previous chip"
      );

      await triggerKeyEvent(document.activeElement, "keydown", "Backspace");
      assert.deepEqual(
        held.value,
        [1],
        "Backspace removes the focused chip too"
      );
      assert.strictEqual(document.activeElement, chipButtons()[0]);
    });

    test("panel field: removing a chip hands focus straight to its neighbour", async function (assert) {
      const held = tracked([1, 2, 3]);
      await renderHeld(held);

      for (const [index, expected] of [
        [1, "Apple"],
        [0, "Cherry"],
      ]) {
        const removed = chipButtons()[index];
        let handedTo;
        removed.addEventListener(
          "focusout",
          (event) => (handedTo = event.relatedTarget),
          { once: true }
        );
        await focus(removed);
        await triggerKeyEvent(removed, "keydown", "Delete");
        assert.strictEqual(
          handedTo?.closest(".d-select__chip")?.dataset.name,
          expected,
          `focus moves from the removed chip to ${expected}, never to the page`
        );
      }
    });

    test("panel field: removing the only chip returns focus to the input", async function (assert) {
      const held = tracked([1]);
      await renderHeld(held);

      await focus(chipButtons()[0]);
      await triggerKeyEvent(document.activeElement, "keydown", "Delete");
      assert.deepEqual(held.value, []);
      assert.strictEqual(document.activeElement, input());
    });

    test("panel field: pressing a chip removes it and returns focus to the input", async function (assert) {
      const held = tracked([1, 2]);
      await renderHeld(held);

      await click(chipButtons()[0]);
      assert.deepEqual(held.value, [2]);
      assert.strictEqual(document.activeElement, input());
    });

    test("panel field: a focus restore after removal yields to focus that moved on", async function (assert) {
      const held = tracked([1, 2, 3]);
      await renderHeld(held);

      await focus(chipButtons()[2]);
      const removal = triggerKeyEvent(
        document.activeElement,
        "keydown",
        "Delete"
      );
      moveFocusNow(find(".after-list"));
      await removal;
      await settled();
      assert.deepEqual(held.value, [1, 2]);
      assert.strictEqual(
        document.activeElement,
        find(".after-list"),
        "a late restore does not pull focus back into the field"
      );
    });

    test("panel field: locked chips stay reachable but cannot be removed", async function (assert) {
      for (const lock of ["disabled", "readonly"]) {
        const held = tracked([1, 2]);
        await renderHeld(held, { [lock]: true });

        const buttons = chipButtons();
        assert.true(
          buttons.every(
            (button) => button.getAttribute("aria-disabled") === "true"
          ),
          `${lock}: chips announce that they are unavailable`
        );
        assert.true(
          buttons.every((button) => !button.disabled),
          `${lock}: chips stay focusable`
        );
        await focus(buttons[1]);
        await triggerKeyEvent(document.activeElement, "keydown", "Delete");
        await click(buttons[0]);
        assert.deepEqual(held.value, [1, 2], `${lock}: nothing is removed`);
      }
    });

    test("panel field: chips name their item and how to remove it", async function (assert) {
      const held = tracked([1]);
      await renderHeld(held);

      const ids = chipButtons()[0].getAttribute("aria-labelledby").split(/\s+/);
      const name = ids
        .map((id) => document.getElementById(id).textContent.trim())
        .join(" ");
      assert.true(
        name.startsWith("Apple"),
        `the name leads with the item: ${name}`
      );
      assert.true(
        name.includes("Press Backspace or Delete to remove"),
        "and says how to remove it"
      );
      const described = (input().getAttribute("aria-describedby") ?? "")
        .split(/\s+/)
        .filter(Boolean)
        .map((id) => document.getElementById(id)?.textContent.trim())
        .join(" ");
      assert.true(
        described.includes("Press Left arrow to reach selected items."),
        `the input explains how to reach the chips: ${described}`
      );
    });

    test("panel field: caret moves clear the active row and arrows bring it back", async function (assert) {
      const held = tracked([]);
      await renderHeld(held);

      await focus(input());
      await type("a");
      assert.dom(activeRow()).exists("a query activates a row");
      for (const key of ["End", "Home"]) {
        await triggerKeyEvent(input(), "keydown", "ArrowDown");
        const event = await dispatched("keydown", () =>
          triggerKeyEvent(input(), "keydown", key)
        );
        assert.false(event?.defaultPrevented, `${key} moves the caret`);
        assert
          .dom(input())
          .doesNotHaveAria(
            "activedescendant",
            `${key} hands reading back to the caret`
          );
      }
      await triggerKeyEvent(input(), "keydown", "ArrowDown");
      assert
        .dom(input())
        .hasAria(
          "activedescendant",
          activeRow().id,
          "ArrowDown reactivates a row"
        );
    });

    test("panel field: the active row is hidden while a chip has focus", async function (assert) {
      const held = tracked([1]);
      await renderHeld(held);

      await focus(input());
      await type("a");
      const active = activeRow();
      assert.dom(active).exists();
      await triggerKeyEvent(input(), "keydown", "Home");
      await triggerKeyEvent(input(), "keydown", "ArrowLeft");
      assert.strictEqual(document.activeElement, chipButtons()[0]);
      assert.strictEqual(activeRow(), null, "no row looks active from a chip");
      await triggerKeyEvent(document.activeElement, "keydown", "ArrowRight");
      assert.strictEqual(document.activeElement, input());
    });

    test("panel field: Escape with a query clears it, and with none leaves it to the page", async function (assert) {
      const held = tracked([]);
      await renderHeld(held);

      await focus(input());
      await type("ap");
      const clearing = await dispatched("keydown", () =>
        triggerKeyEvent(input(), "keydown", "Escape")
      );
      assert.true(clearing?.defaultPrevented, "Escape is consumed to clear");
      assert.dom(input()).hasValue("", "the query is cleared");

      const leaving = await dispatched("keydown", () =>
        triggerKeyEvent(input(), "keydown", "Escape")
      );
      assert.false(
        leaving?.defaultPrevented,
        "an empty field leaves Escape alone"
      );
    });

    test("panel field: the search shows the shared placeholder unless one is given", async function (assert) {
      const held = tracked([]);
      const setHeld = (next) => (held.value = next);
      await render(
        <template>
          <DSelectList
            class="default-placeholder"
            @onChange={{setHeld}}
            @options={{FRUIT}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          />
          <DSelectList
            class="own-placeholder"
            @onChange={{setHeld}}
            @options={{FRUIT}}
            @texts={{hash ariaLabel="Fruit" searchPlaceholder="Find fruit"}}
            @value={{held.value}}
          />
        </template>
      );

      assert
        .dom(input(".default-placeholder"))
        .hasAttribute("placeholder", i18n("d_select.search_placeholder"));
      assert
        .dom(input(".own-placeholder"))
        .hasAttribute("placeholder", "Find fruit");
    });

    test("panel field: a touch screen reader gets no active descendant and keeps its own focus", async function (assert) {
      sinon.stub(capabilities, "isIOS").value(true);
      const held = tracked([]);
      await renderHeld(held);

      // A screen reader's double-tap activates the field with a virtual click.
      input().dispatchEvent(
        new MouseEvent("click", { bubbles: true, cancelable: true, detail: 0 })
      );
      await focus(input());
      await type("an");
      assert
        .dom(input())
        .doesNotHaveAria(
          "activedescendant",
          "the reader's own cursor walks the results"
        );
      assert.strictEqual(rows().length, 1, "the results still render");

      document.activeElement.blur();
      rows()[0].dispatchEvent(
        new MouseEvent("click", { bubbles: true, cancelable: true, detail: 0 })
      );
      await settled();
      assert.deepEqual(held.value, [2], "a double-tap picks the row");
      assert.notStrictEqual(
        document.activeElement,
        input(),
        "the pick does not pull the reader back to the search"
      );
    });

    test("panel field: touch without a screen reader keeps the active descendant", async function (assert) {
      sinon.stub(capabilities, "isIOS").value(true);
      const held = tracked([]);
      await renderHeld(held);

      input().dispatchEvent(
        new PointerEvent("pointerdown", { bubbles: true, pointerType: "touch" })
      );
      await focus(input());
      await type("an");
      assert
        .dom(input())
        .hasAria("activedescendant", activeRow().id, "a tap keeps the cursor");
    });

    test("panel field: desktop keeps the active descendant however focus arrives", async function (assert) {
      const held = tracked([]);
      await renderHeld(held);

      await focus(input());
      await type("an");
      assert.dom(input()).hasAria("activedescendant", activeRow().id);
    });

    test("panel field: chips are only as tall as their label", async function (assert) {
      const held = tracked([1, 2]);
      await renderHeld(held);

      for (const chip of chips()) {
        assert.strictEqual(
          chip.offsetHeight,
          chip.querySelector(".d-select__chip-label").offsetHeight,
          `${chip.dataset.name}: the remove target does not stretch the chip`
        );
      }
    });

    test("panel field: held values resolve one at a time through @resolveValue", async function (assert) {
      const held = tracked([2, 4]);
      const setHeld = (next) => (held.value = next);
      const load = fruitLoader();
      const resolveValue = async (id) => FRUIT.find((item) => item.id === id);
      await render(
        <template>
          <DSelectList
            @load={{load}}
            @onChange={{setHeld}}
            @resolveValue={{resolveValue}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          />
        </template>
      );

      assert.deepEqual(
        chips().map((chip) => chip.dataset.name),
        ["Banana", "Date"],
        "each held id resolves to its item"
      );
    });

    test("panel field: :selectionLoading stands in for chips while they resolve", async function (assert) {
      const held = tracked([1]);
      const setHeld = (next) => (held.value = next);
      const load = fruitLoader();
      let release;
      const gate = new Promise((resolve) => (release = resolve));
      const resolveValues = async (ids) => {
        await gate;
        return FRUIT.filter((item) => ids.includes(item.id));
      };
      const rendering = render(
        <template>
          <DSelectList
            @load={{load}}
            @onChange={{setHeld}}
            @resolveValues={{resolveValues}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          >
            <:selectionLoading><span
                class="pending-chip"
              >…</span></:selectionLoading>
          </DSelectList>
        </template>
      );
      try {
        await waitFor(".d-select.--list .pending-chip");
        assert
          .dom(".d-select.--list .d-select__chips .pending-chip")
          .exists("the consumer's placeholder fills the chip slot");
      } finally {
        release();
        await rendering;
      }
      assert.deepEqual(
        chips().map((chip) => chip.dataset.name),
        ["Apple"]
      );
    });

    test("panel field: a surrounding label focuses the input, not a chip", async function (assert) {
      const held = tracked([1, 2]);
      const setHeld = (next) => (held.value = next);
      await render(
        <template>
          <label class="field-label">
            Pick fruit
            <DSelectList
              @onChange={{setHeld}}
              @options={{FRUIT}}
              @texts={{hash ariaLabel="Fruit"}}
              @value={{held.value}}
            />
          </label>
        </template>
      );

      await click(".field-label");
      assert.strictEqual(document.activeElement, input());
      assert.deepEqual(
        held.value,
        [1, 2],
        "activating the label removes nothing"
      );
    });
  });

  module("hideSelected and listHeader", function () {
    test("DSelectList hideSelected moves picked rows out of the list without a reload", async function (assert) {
      const held = tracked([]);
      const setHeld = (next) => (held.value = next);
      const calls = [];
      const load = fruitLoader(calls);
      await render(
        <template>
          <DSelectList
            @hideSelected={{true}}
            @load={{load}}
            @onChange={{setHeld}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          />
        </template>
      );

      const requests = calls.length;
      await click(rows().find((row) => row.textContent.includes("Banana")));
      assert.deepEqual(held.value, [2], "Banana was picked");
      assert.false(
        rowNames().includes("Banana"),
        "the picked row left the list"
      );

      await click(chips()[0].querySelector("button"));
      assert.true(rowNames().includes("Banana"), "the removed row came back");
      assert.strictEqual(calls.length, requests, "no request in between");
    });

    test("DSelectList hideSelected drops the per-row selection marker", async function (assert) {
      const held = tracked([1]);
      const setHeld = (next) => (held.value = next);
      await render(
        <template>
          <DSelectList
            @hideSelected={{true}}
            @onChange={{setHeld}}
            @options={{FRUIT}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          />
        </template>
      );

      assert.strictEqual(rows().length, 3, "the held row is left out");
      assert
        .dom(".d-select.--list .d-select__option-selected-icon")
        .doesNotExist(
          "no row carries a marker that could only ever read unselected"
        );
    });

    test("DSelectList listHeader shows with an empty query from a load source", async function (assert) {
      const held = tracked([]);
      const setHeld = (next) => (held.value = next);
      const load = fruitLoader();
      await render(
        <template>
          <DSelectList
            @load={{load}}
            @onChange={{setHeld}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          >
            <:listHeader as |state|>
              {{#unless state.filter}}
                <span class="test-suggested">Suggested</span>
              {{/unless}}
            </:listHeader>
          </DSelectList>
        </template>
      );

      assert.dom(".test-suggested").exists("shown with an empty query");
      assert
        .dom(".d-select.--list [role='listbox'] .test-suggested")
        .doesNotExist("the header sits outside the listbox");

      await focus(input());
      await type("an");
      assert.dom(".test-suggested").doesNotExist("hidden while typing");
    });
  });

  module("loading", function () {
    test("DSelectList static re-query shows placeholders in place of its rows", async function (assert) {
      const held = tracked([]);
      const setHeld = (next) => (held.value = next);
      // Wrapping pills, where a placeholder narrower than its row would reflow the list.
      const pills = document.createElement("style");
      pills.textContent =
        ".test-pills .d-select__options { display: flex; flex-wrap: wrap; }" +
        ".test-pills .d-select__option { flex: 0 0 auto; }";
      document.head.append(pills);
      registerDestructor(this.owner, () => pills.remove());
      const gate = gatedLoader();
      const load = gate.load;
      await render(
        <template>
          <DSelectList
            class="test-pills"
            @debounce={{false}}
            @load={{load}}
            @onChange={{setHeld}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
            @virtualized={{false}}
          />
        </template>
      );

      const list = () => find(".d-select.--list .d-select__options");
      const rowCount = rows().length;
      const height = list().offsetHeight;
      const widths = rows().map((row) => row.offsetWidth);
      await focus(input());
      gate.hold();
      try {
        fillIn(input(), "an");
        // Past the feedback delay, so the slow answer earns placeholders.
        await new Promise((resolve) => setTimeout(resolve, 450));

        assert
          .dom(".d-select.--list .d-select__listbox--loading")
          .doesNotExist("no separate placeholder list replaces the rows");
        assert.strictEqual(
          findAll(
            ".d-select.--list .d-select__options .d-select__option.--placeholder"
          ).length,
          rowCount,
          "one placeholder per row it stands in for"
        );
        assert.strictEqual(
          findAll(".d-select.--list [role='option']").length,
          0,
          "placeholders are not options"
        );
        assert.deepEqual(
          findAll(
            ".d-select.--list .d-select__options .d-select__option.--placeholder"
          ).map((row) => row.offsetWidth),
          widths,
          "each placeholder keeps the width of the row it replaces, so wrapping holds"
        );
        assert.strictEqual(
          list()?.offsetHeight,
          height,
          "the list keeps its height"
        );
      } finally {
        // A held request keeps a test waiter open; releasing it in finally stops one failure
        // from stalling every later test.
        gate.release();
      }
      await settled();
      assert.deepEqual(
        rowNames(),
        ["Banana"],
        "the answer replaces the placeholders"
      );
      assert
        .dom(".d-select.--list .d-select__option.--placeholder")
        .doesNotExist();
    });

    test("DSelectList static first load lays its placeholders out as rows", async function (assert) {
      const held = tracked([]);
      const setHeld = (next) => (held.value = next);
      const gate = gatedLoader();
      const load = gate.load;
      gate.hold();
      const rendered = render(
        <template>
          <DSelectList
            @debounce={{false}}
            @load={{load}}
            @onChange={{setHeld}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
            @virtualized={{false}}
          />
        </template>
      );
      let placeholderHeights;
      try {
        await new Promise((resolve) => setTimeout(resolve, 50));

        assert.true(
          findAll(
            ".d-select.--list .d-select__options .d-select__option.--placeholder"
          ).length > 0,
          "placeholders render as rows inside the list, where row styles apply"
        );
        assert.strictEqual(
          findAll(".d-select.--list [role='option']").length,
          0,
          "placeholders are not options"
        );
        placeholderHeights = findAll(
          ".d-select.--list .d-select__options .d-select__option.--placeholder"
        ).map((row) => row.offsetHeight);
      } finally {
        // A held request keeps a test waiter open; releasing it in finally stops one failure
        // from stalling every later test.
        gate.release();
      }
      await rendered;
      await settled();
      assert.strictEqual(
        rows().length,
        FRUIT.length,
        "the answer replaces them"
      );
      const rowHeight = rows()[0].offsetHeight;
      assert.true(
        placeholderHeights.every((height) => height === rowHeight),
        `each placeholder is a row's height (${placeholderHeights.join(", ")} vs ${rowHeight})`
      );
    });

    test("DSelectList list header state reports the query its results answer", async function (assert) {
      const held = tracked([]);
      const setHeld = (next) => (held.value = next);
      const gate = gatedLoader();
      const load = gate.load;
      await render(
        <template>
          <DSelectList
            @debounce={{false}}
            @load={{load}}
            @onChange={{setHeld}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
            @virtualized={{false}}
          >
            <:listHeader as |state|>
              {{#unless state.query}}
                <span class="test-suggested">Suggested</span>
              {{/unless}}
            </:listHeader>
          </DSelectList>
        </template>
      );

      await focus(input());
      gate.hold();
      try {
        fillIn(input(), "an");
        await new Promise((resolve) => setTimeout(resolve, 50));
        assert
          .dom(".test-suggested")
          .exists(
            "the header stays while the shown rows still answer the empty query"
          );
      } finally {
        // A held request keeps a test waiter open; releasing it in finally stops one failure
        // from stalling every later test.
        gate.release();
      }
      await settled();
      assert
        .dom(".test-suggested")
        .doesNotExist("the header changes with the rows it describes");
    });
    test("DSelectList state separates a pending search from a showing skeleton", async function (assert) {
      const held = tracked([]);
      const setHeld = (next) => (held.value = next);
      const gate = gatedLoader();
      const load = gate.load;
      await render(
        <template>
          <DSelectList
            @debounce={{false}}
            @load={{load}}
            @onChange={{setHeld}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
            @virtualized={{false}}
          >
            <:listHeader as |state|>
              <span class="test-query">{{state.query}}</span>
              <span class="test-pending">{{if state.pending "yes" "no"}}</span>
              <span class="test-skeleton">
                {{~if state.showingSkeleton "yes" "no"~}}
              </span>
            </:listHeader>
          </DSelectList>
        </template>
      );

      await focus(input());
      assert.dom(".test-pending").hasText("no", "nothing is in flight at rest");
      gate.hold();
      try {
        const frames = recordHeaderFrames();
        fillIn(input(), "an");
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
        // A held request keeps a test waiter open; releasing it in finally stops one failure
        // from stalling every later test.
        gate.release();
      }
      await settled();
      assert.dom(".test-pending").hasText("no");
      assert.dom(".test-skeleton").hasText("no");
      assert
        .dom(".test-query")
        .hasText("an", "the new results answer the new search");
    });
  });

  module("pointer", function () {
    test("DSelectList keeps focus in its search when a row is pressed", async function (assert) {
      const held = tracked([]);
      const setHeld = (next) => (held.value = next);
      const load = fruitLoader();
      await render(
        <template>
          <DSelectList
            @load={{load}}
            @onChange={{setHeld}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          />
        </template>
      );

      await focus(input());
      await type("a");
      const row = rows()[0];
      const down = await dispatched("mousedown", () =>
        triggerEvent(row, "mousedown")
      );
      assert.true(down?.defaultPrevented, "the press does not move focus");
      await click(row);
      await type("Ch");

      assert.strictEqual(
        document.activeElement,
        input(),
        "the search kept focus"
      );
      assert.dom(input()).hasValue("Ch", "typing goes to the search");
    });

    test("DSelectList takes focus from a sibling when its row is pressed", async function (assert) {
      const first = tracked([]);
      const setFirst = (next) => (first.value = next);
      const second = tracked([]);
      const setSecond = (next) => (second.value = next);
      const load = fruitLoader();
      await render(
        <template>
          <div class="test-a">
            <DSelectList
              @load={{load}}
              @onChange={{setFirst}}
              @texts={{hash ariaLabel="First"}}
              @value={{first.value}}
            />
          </div>
          <div class="test-b">
            <DSelectList
              @load={{load}}
              @onChange={{setSecond}}
              @texts={{hash ariaLabel="Second"}}
              @value={{second.value}}
            />
          </div>
        </template>
      );

      await focus(input(".test-a"));
      const row = rows(".test-b")[0];
      await triggerEvent(row, "mousedown");
      await click(row);

      assert.strictEqual(
        document.activeElement,
        input(".test-b"),
        "focus moved to the second search"
      );
      await type("Ch", ".test-b");
      assert.dom(input(".test-b")).hasValue("Ch", "typing goes to the second");
      assert.dom(input(".test-a")).hasValue("", "the first is untouched");
    });
  });

  module("at rest", function () {
    test("DSelectList clears its cursor when focus leaves and re-seeds on return", async function (assert) {
      const held = tracked([]);
      const setHeld = (next) => (held.value = next);
      const load = fruitLoader();
      await render(
        <template>
          <DSelectList
            @load={{load}}
            @onChange={{setHeld}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          />
          <button class="test-outside" type="button">Outside</button>
        </template>
      );

      await focus(input());
      await type("an");
      assert.dom(activeRow()).exists("active while focused");

      await focus(".test-outside");

      assert.strictEqual(activeRow(), null, "no active row at rest");
      assert
        .dom(input())
        .doesNotHaveAria("activedescendant", "no active descendant at rest");
      assert.dom(input()).hasValue("an", "the query is kept");

      await focus(input());

      assert.dom(activeRow()).exists("the cursor seeds again on return");
    });

    test("DSelectList seeds nothing for results that settle after focus left", async function (assert) {
      const held = tracked([]);
      const setHeld = (next) => (held.value = next);
      const gate = gatedLoader();
      const load = gate.load;
      await render(
        <template>
          <DSelectList
            @debounce={{false}}
            @load={{load}}
            @onChange={{setHeld}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          />
          <button class="test-outside" type="button">Outside</button>
        </template>
      );

      await focus(input());
      gate.hold();
      fillIn(input(), "an");
      await new Promise((resolve) => setTimeout(resolve, 0));
      moveFocusNow(find(".test-outside"));
      gate.release();
      await settled();

      assert.dom(".d-select.--list [role='option']").exists("results arrived");
      assert.strictEqual(activeRow(), null, "nothing was seeded at rest");
    });

    test("DSelectList clears its cursor when an outside change reaches the cap", async function (assert) {
      const held = tracked([1]);
      const setHeld = (next) => (held.value = next);
      await render(
        <template>
          <DSelectList
            @maximum={{2}}
            @onChange={{setHeld}}
            @options={{FRUIT}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          />
        </template>
      );

      await focus(input());
      await type("e");
      assert.dom(activeRow()).exists("active below the cap");

      held.value = [1, 2];
      await settled();
      assert.strictEqual(activeRow(), null, "no active row at the cap");
    });

    test("DSelectList keeps focus ownership when a middle chip is removed", async function (assert) {
      const held = tracked([1, 2, 3]);
      const setHeld = (next) => (held.value = next);
      await render(
        <template>
          <DSelectList
            @onChange={{setHeld}}
            @options={{FRUIT}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          />
        </template>
      );

      await focus(input());
      await type("e");
      await click(chips()[1].querySelector("button"));

      assert.true(
        root().contains(document.activeElement),
        "focus stayed inside the select"
      );
      await focus(input());
      assert.dom(activeRow()).exists("the cursor is still available");
    });
  });

  module("announcements", function () {
    test("DSelectList speaks nothing when rendered", async function (assert) {
      const first = tracked([]);
      const setFirst = (next) => (first.value = next);
      const second = tracked([]);
      const setSecond = (next) => (second.value = next);
      const load = fruitLoader();
      await render(
        <template>
          <DSelectList
            @load={{load}}
            @onChange={{setFirst}}
            @texts={{hash ariaLabel="First"}}
            @value={{first.value}}
          />
          <DSelectList
            @load={{load}}
            @onChange={{setSecond}}
            @texts={{hash ariaLabel="Second"}}
            @value={{second.value}}
          />
        </template>
      );

      assert.strictEqual(this.announce.callCount, 0, "rendering is silent");
    });

    // A query that matches nothing reports "no results" without moving the cursor. A narrowing
    // query would move it, and the moved row announces itself in place of the count.
    test("DSelectList reports results while focused and drops a late report after focus moves", async function (assert) {
      const first = tracked([]);
      const setFirst = (next) => (first.value = next);
      const second = tracked([]);
      const setSecond = (next) => (second.value = next);
      const gate = gatedLoader();
      const load = gate.load;
      await render(
        <template>
          <div class="test-a">
            <DSelectList
              @debounce={{false}}
              @load={{load}}
              @onChange={{setFirst}}
              @texts={{hash ariaLabel="First"}}
              @value={{first.value}}
            />
          </div>
          <div class="test-b">
            <DSelectList
              @onChange={{setSecond}}
              @options={{FRUIT}}
              @texts={{hash ariaLabel="Second"}}
              @value={{second.value}}
            />
          </div>
        </template>
      );
      await focus(input(".test-a"));
      await type("zzz", ".test-a");
      assert.true(
        this.announce.called,
        "a query in the focused select reports its results"
      );

      this.announce.resetHistory();
      gate.hold();
      fillIn(input(".test-a"), "qqq");
      await new Promise((resolve) => setTimeout(resolve, 0));
      moveFocusNow(input(".test-b"));
      moveFocusNow(input(".test-a"));
      moveFocusNow(input(".test-b"));
      gate.release();
      await settled();

      const spoken = this.announce.getCalls().map((call) => call.args[0]);
      assert.deepEqual(
        spoken,
        [],
        `the first select's late report is dropped: ${spoken.join(" | ")}`
      );
    });

    test("DSelectList always speaks an add, even while unfocused", async function (assert) {
      const held = tracked([]);
      const setHeld = (next) => (held.value = next);
      await render(
        <template>
          <DSelectList
            @onChange={{setHeld}}
            @options={{FRUIT}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          />
        </template>
      );

      this.announce.resetHistory();
      await click(rows()[0]);

      const spoken = this.announce.getCalls().map((call) => call.args[0]);
      assert.true(
        spoken.some((text) => text.includes("Apple")),
        `the add is spoken: ${spoken.join(" | ")}`
      );
    });

    test("DSelectList renders and speaks nothing for an empty query with no rows", async function (assert) {
      const held = tracked([]);
      const setHeld = (next) => (held.value = next);
      const load = async () => [];
      await render(
        <template>
          <DSelectList
            @load={{load}}
            @onChange={{setHeld}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          />
        </template>
      );

      await focus(input());

      assert.dom(".d-select.--list .d-select__empty").doesNotExist();
      assert.strictEqual(this.announce.callCount, 0, "nothing is spoken");

      await type("zzz");
      assert
        .dom(".d-select.--list .d-select__empty")
        .exists("a query with no rows still says so");
    });
  });

  module("lifecycle and reload", function () {
    test("DSelectList reloads when its load context changes, focused or not", async function (assert) {
      const held = tracked([]);
      const setHeld = (next) => (held.value = next);
      const context = tracked({ scope: "a" });
      const calls = [];
      const load = async (filter, { context: requestContext }) => {
        calls.push(requestContext?.scope);
        return FRUIT;
      };
      await render(
        <template>
          <DSelectList
            @load={{load}}
            @loadContext={{context.value}}
            @onChange={{setHeld}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          />
        </template>
      );

      context.value = { scope: "b" };
      await settled();
      assert.strictEqual(calls.at(-1), "b", "reloaded while unfocused");

      await focus(input());
      context.value = { scope: "c" };
      await settled();
      assert.strictEqual(calls.at(-1), "c", "reloaded while focused");
    });

    test("DSelectList footer state has no close", async function (assert) {
      const held = tracked([]);
      const setHeld = (next) => (held.value = next);
      let footer;
      const capture = (state) => {
        footer = state;
      };
      await render(
        <template>
          <DSelectList
            @onChange={{setHeld}}
            @options={{FRUIT}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          >
            <:footer as |state|>
              {{capture state}}
            </:footer>
          </DSelectList>
        </template>
      );

      assert.strictEqual(footer?.close, undefined, "no close in the state");
      assert.false(footer?.hasValue, "the state is live");
    });

    test("DSelectList searchIcon trails its search field", async function (assert) {
      const held = tracked([]);
      const setHeld = (next) => (held.value = next);
      await render(
        <template>
          <DSelectList
            @onChange={{setHeld}}
            @options={{FRUIT}}
            @searchIcon="magnifying-glass"
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          />
        </template>
      );

      const filter = find(".d-select__filter");
      const icon = find(".d-icon-magnifying-glass");
      assert.dom(icon).hasAttribute("aria-hidden", "true");
      assert.strictEqual(
        filter.compareDocumentPosition(icon),
        Node.DOCUMENT_POSITION_FOLLOWING,
        "the icon follows the input"
      );
    });

    test("DSelectList suppressFooter drops a passed footer", async function (assert) {
      const held = tracked([]);
      const setHeld = (next) => (held.value = next);
      await render(
        <template>
          <DSelectList
            @onChange={{setHeld}}
            @options={{FRUIT}}
            @suppressFooter={{true}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          >
            <:footer>
              <span class="test-footer">Footer</span>
            </:footer>
          </DSelectList>
        </template>
      );

      assert.dom("[role='listbox']").exists("the list renders");
      assert.dom(".d-select__footer").doesNotExist("no footer region");
      assert.dom(".test-footer").doesNotExist("no footer content");
    });
  });

  module("locked", function () {
    for (const multiple of [true, false]) {
      test(`DSelectList disabled locks the input and rows (multiple: ${multiple})`, async function (assert) {
        const held = tracked(multiple ? [1] : 1);
        const onChange = sinon.spy();
        await render(
          <template>
            <DSelectList
              @disabled={{true}}
              @multiple={{multiple}}
              @onChange={{onChange}}
              @options={{FRUIT}}
              @texts={{hash ariaLabel="Fruit"}}
              @value={{held.value}}
            />
          </template>
        );

        assert.dom(input()).isDisabled();
        assert.dom(rows()[0]).hasAria("disabled", "true");
        await click(rows()[1]);
        assert.false(onChange.called, "a row press changes nothing");
      });
    }

    test("DSelectList readonly keeps the input readable but blocks changes", async function (assert) {
      const held = tracked([1]);
      const onChange = sinon.spy();
      await render(
        <template>
          <DSelectList
            @onChange={{onChange}}
            @options={{FRUIT}}
            @readonly={{true}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          />
        </template>
      );

      assert.dom(input()).hasAttribute("readonly");
      assert.dom(rows()[0]).hasAria("disabled", "true");
      await click(rows()[1]);
      await focus(input());
      await triggerKeyEvent(input(), "keydown", "Backspace");
      assert.false(onChange.called, "nothing changes");
    });
  });

  module("escape", function () {
    test("DSelectList leaves Escape alone when standalone", async function (assert) {
      const held = tracked([]);
      const setHeld = (next) => (held.value = next);
      await render(
        <template>
          <DSelectList
            @onChange={{setHeld}}
            @options={{FRUIT}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          />
        </template>
      );

      await focus(input());
      const event = await dispatched("keydown", () =>
        triggerKeyEvent(input(), "keydown", "Escape")
      );
      assert.false(
        event?.defaultPrevented,
        "Escape reaches the page unconsumed"
      );
    });

    test("DSelectList lets a containing menu close on Escape", async function (assert) {
      const held = tracked([]);
      const setHeld = (next) => (held.value = next);
      await render(
        <template>
          <DMenu @identifier="test-panel" @inline={{true}} @label="Open panel">
            <:content>
              <DSelectList
                @onChange={{setHeld}}
                @options={{FRUIT}}
                @texts={{hash ariaLabel="Fruit"}}
                @value={{held.value}}
              />
            </:content>
          </DMenu>
        </template>
      );

      await click(".fk-d-menu__trigger");
      assert.dom(".d-select.--list").exists("the panel is open");
      await focus(input());
      await triggerKeyEvent(input(), "keydown", "Escape");
      assert.dom(".d-select.--list").doesNotExist("the menu closed");
    });
  });

  module("two in one container", function () {
    test("DSelectList instances keep independent queries, values and cursors", async function (assert) {
      const first = tracked([]);
      const setFirst = (next) => (first.value = next);
      const second = tracked([]);
      const setSecond = (next) => (second.value = next);
      await render(
        <template>
          <div class="test-a">
            <DSelectList
              @onChange={{setFirst}}
              @options={{FRUIT}}
              @texts={{hash ariaLabel="First"}}
              @value={{first.value}}
            />
          </div>
          <div class="test-b">
            <DSelectList
              @onChange={{setSecond}}
              @options={{FRUIT}}
              @texts={{hash ariaLabel="Second"}}
              @value={{second.value}}
            />
          </div>
        </template>
      );

      await focus(input(".test-a"));
      await type("an", ".test-a");
      await triggerKeyEvent(input(".test-a"), "keydown", "Enter");
      await focus(input(".test-b"));
      await type("Ch", ".test-b");

      assert.deepEqual(first.value, [2], "the first picked Banana");
      assert.deepEqual(second.value, [], "the second picked nothing");
      assert.dom(input(".test-b")).hasValue("Ch");
      assert.strictEqual(activeRow(".test-a"), null, "the first is at rest");
      assert.dom(activeRow(".test-b")).hasText("Cherry");
    });
  });

  module("rows", function () {
    test("DSelectList virtualized by default loads the next page at the end", async function (assert) {
      // The suite renders lists unwindowed by default; the end-of-list signal needs windowing.
      enableVirtualization();
      try {
        const held = tracked([]);
        const setHeld = (next) => (held.value = next);
        const many = Array.from({ length: 120 }, (_, i) => ({
          id: i + 1,
          name: `Item ${i + 1}`,
        }));
        const offsets = [];
        const load = async (filter, { offset = 0, limit = 50 }) => {
          offsets.push(offset);
          return {
            options: many.slice(offset, offset + limit),
            hasMore: offset + limit < many.length,
          };
        };
        await render(
          <template>
            <DSelectList
              @load={{load}}
              @onChange={{setHeld}}
              @texts={{hash ariaLabel="Items"}}
              @value={{held.value}}
            />
          </template>
        );

        const scroller = find(".d-select.--list .d-virtual-list");
        assert.true(
          rows().length < many.length,
          "the virtualized list mounts a window"
        );
        scroller.scrollTop = scroller.scrollHeight;
        await triggerEvent(scroller, "scroll");
        await settledAfterFrame();

        assert.true(offsets.length > 1, "scrolling to the end loaded a page");
      } finally {
        disableVirtualization();
      }
    });

    test("DSelectList static renders every row in normal flow", async function (assert) {
      const held = tracked([]);
      const setHeld = (next) => (held.value = next);
      const many = Array.from({ length: 80 }, (_, i) => ({
        id: i + 1,
        name: `Item ${i + 1}`,
      }));
      await render(
        <template>
          <DSelectList
            @onChange={{setHeld}}
            @options={{many}}
            @texts={{hash ariaLabel="Items"}}
            @value={{held.value}}
            @virtualized={{false}}
          />
        </template>
      );

      assert.strictEqual(rows().length, many.length, "every row renders");
      assert.true(
        rows().every(
          (row) => !row.style.position && !row.style.transform && !row.style.top
        ),
        "no row carries positioning styles"
      );
      assert.dom(listbox()).hasAttribute("tabindex", "-1");
    });

    test("DSelectList static warns about a paginating source", async function (assert) {
      const held = tracked([]);
      const setHeld = (next) => (held.value = next);
      const warn = sinon.stub(console, "warn");
      const load = async () => ({ options: FRUIT, hasMore: true });
      await render(
        <template>
          <DSelectList
            @load={{load}}
            @onChange={{setHeld}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
            @virtualized={{false}}
          />
        </template>
      );

      assert.true(
        warn
          .getCalls()
          .some((call) => /DSelectList/.test(String(call.args[0]))),
        "a debug warning names the component"
      );
      assert.strictEqual(rows().length, FRUIT.length, "the first page shows");
    });

    for (const virtualized of [true, false]) {
      test(`DSelectList scrolls the active row into view (virtualized: ${virtualized})`, async function (assert) {
        const held = tracked([]);
        const setHeld = (next) => (held.value = next);
        const many = Array.from({ length: 60 }, (_, i) => ({
          id: i + 1,
          name: `Item ${i + 1}`,
        }));
        await render(
          <template>
            <DSelectList
              @onChange={{setHeld}}
              @options={{many}}
              @texts={{hash ariaLabel="Items"}}
              @value={{held.value}}
              @virtualized={{virtualized}}
            />
          </template>
        );

        await focus(input());
        await type("Item");
        await triggerKeyEvent(input(), "keydown", "PageDown");

        const active = activeRow();
        assert.dom(active).hasText("Item 60", "the last row is active");
        const box = active.getBoundingClientRect();
        const view = listbox()
          .closest(".d-select__options, .d-virtual-list, [role='listbox']")
          .getBoundingClientRect();
        assert.true(
          box.bottom <= view.bottom + 1,
          "the row's bottom is visible"
        );
        assert.true(box.top >= view.top - 1, "the row's top is visible");
      });
    }
  });

  module("groups", function () {
    test("groups rows under the headers @groupHeader builds", async function (assert) {
      const groupBy = (fruit) => (fruit.id % 2 ? "odd" : "even");
      const groupHeader = (key) => (key === "odd" ? "Odd" : "Even");

      await render(
        <template>
          <DSelectList
            @groupBy={{groupBy}}
            @groupHeader={{groupHeader}}
            @multiple={{false}}
            @options={{FRUIT}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{null}}
          />
        </template>
      );

      assert.deepEqual(
        findAll(".d-select.--list .d-select__group-header").map((header) =>
          header.textContent.trim()
        ),
        ["Odd", "Even"]
      );
      assert.deepEqual(
        rows().map((row) => row.dataset.name),
        ["Apple", "Cherry", "Banana", "Date"],
        "each group's rows follow its header"
      );
    });
  });

  module("single", function () {
    /** A single list over the fruit, recording every change it emits. */
    async function renderSingle(held, extra = {}) {
      const changes = [];
      const setHeld = (next, item) => {
        changes.push([next, item?.name]);
        held.value = next;
      };
      await render(
        <template>
          <DSelectList
            @multiple={{false}}
            @onChange={{setHeld}}
            @onSelect={{extra.onSelect}}
            @options={{FRUIT}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
            @virtualized={{extra.virtualized}}
          />
        </template>
      );
      return changes;
    }

    test("a pressed row replaces the held value", async function (assert) {
      const held = tracked(1);
      const changes = await renderSingle(held);

      await click(rows()[1]);

      assert.deepEqual(changes, [[2, "Banana"]], "emits the value and item");
      assert.deepEqual(
        rows().map((row) => row.getAttribute("aria-selected")),
        ["false", "true", "false", "false"],
        "only the new row reads as selected"
      );
      assert.dom(root()).hasAttribute("data-value", "2");
    });

    test("Enter on the active row replaces the held value", async function (assert) {
      const held = tracked(1);
      const changes = await renderSingle(held);

      await focus(input());
      await type("cher");
      await triggerKeyEvent(input(), "keydown", "Enter");

      assert.deepEqual(changes, [[3, "Cherry"]]);
      assert.strictEqual(
        document.activeElement,
        input(),
        "focus stays in the search"
      );
    });

    test("the search says which value is held, as no chip shows it", async function (assert) {
      const held = tracked(2);
      await renderSingle(held);

      /** The texts the search field's description points at. */
      const described = () =>
        (input().getAttribute("aria-describedby") ?? "")
          .split(" ")
          .map((id) => document.getElementById(id)?.textContent.trim());

      assert.true(described().includes("Selected Banana"));

      await click(rows()[2]);
      assert.true(described().includes("Selected Cherry"), "it follows a pick");
      assert.false(described().includes("Selected Banana"));

      held.value = null;
      await settled();
      assert.false(
        described().some((text) => text?.startsWith("Selected")),
        "nothing held, nothing said"
      );
    });

    test("pressing the held row keeps it, and reports the pick", async function (assert) {
      const held = tracked(2);
      const picks = [];
      const onSelect = (value, item) => picks.push([value, item?.name]);
      const changes = await renderSingle(held, { onSelect });

      await click(rows()[1]);

      assert.deepEqual(changes, [], "nothing changes");
      assert.deepEqual(picks, [[2, "Banana"]], "the re-pick is reported");
      assert.dom(rows()[1]).hasAria("selected", "true");
    });

    test("focus returns to the held row, and a query moves to its first match", async function (assert) {
      const held = tracked(3);
      await renderSingle(held);

      assert.strictEqual(activeRow(), null, "nothing active at rest");
      await focus(input());
      assert.dom(activeRow()).hasText("Cherry", "the held row is active");
      await fillIn(input(), "an");
      assert
        .dom(activeRow())
        .hasText("Banana", "a query takes its first match");
      await fillIn(input(), "");
      assert.dom(activeRow()).hasText("Cherry", "an empty query returns to it");
    });

    test("a held row in a first page that arrives after focus becomes active", async function (assert) {
      const held = tracked(3);
      const gate = gatedLoader();
      const load = gate.load;
      const valueRecords = [FRUIT[2]];
      gate.hold();
      const rendered = render(
        <template>
          <DSelectList
            @debounce={{false}}
            @load={{load}}
            @multiple={{false}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
            @valueRecords={{valueRecords}}
          />
        </template>
      );
      await new Promise((resolve) => setTimeout(resolve, 0));
      moveFocusNow(input());
      gate.release();
      await rendered;
      await settled();

      assert.dom(activeRow()).hasText("Cherry");
    });

    test("shows the held value by its selected row, without chips", async function (assert) {
      const held = tracked(2);
      await renderSingle(held);

      assert.strictEqual(chips().length, 0, "no chip repeats the row");
      assert.dom(input()).exists("the field is the search alone");
      const [field, list] = [input(), listbox()].map((inner) =>
        [...root().children].find((child) => child.contains(inner))
      );
      assert.strictEqual(
        list.offsetTop - (field.offsetTop + field.offsetHeight),
        parseFloat(getComputedStyle(root()).rowGap),
        "one gap separates the search from the rows"
      );
      assert.dom(rows()[1]).hasAria("selected", "true");
    });

    test("Backspace on an empty query removes the held item and says so", async function (assert) {
      const held = tracked(2);
      const changes = await renderSingle(held);

      await focus(input());
      await triggerKeyEvent(input(), "keydown", "Backspace");

      assert.deepEqual(changes, [[null, undefined]]);
      assert.true(
        this.announce.calledWithMatch(sinon.match("Selection cleared")),
        "the removal is announced"
      );
    });

    test("a pick is spoken, as there is no trigger to read it back", async function (assert) {
      const held = tracked(null);
      await renderSingle(held);

      this.announce.resetHistory();
      await click(rows()[0]);

      const spoken = this.announce.getCalls().map((call) => call.args[0]);
      assert.true(
        spoken.includes("Selected Apple"),
        `the pick is spoken: ${spoken.join(" | ")}`
      );
    });

    test("dSelect() picks on a single list, which has no chip to remove", async function (assert) {
      const held = tracked(1);
      const changes = await renderSingle(held);
      const select = dSelect(".d-select.--list");

      await select.selectByName("Date");

      assert.deepEqual(changes, [[4, "Date"]]);
      assert.dom(root()).doesNotHaveAttribute("data-selection-removal");
      await assert.rejects(
        select.remove(4),
        /unknown selection removal model/,
        "removal by value has nothing to press"
      );
    });

    test("the listbox allows one selection in either body", async function (assert) {
      const held = tracked(null);
      const virtualized = tracked(true);
      await renderSingle(held, {
        get virtualized() {
          return virtualized.value;
        },
      });

      assert.dom(listbox()).doesNotHaveAttribute("aria-multiselectable");

      virtualized.value = false;
      await settled();

      assert
        .dom(listbox())
        .doesNotHaveAttribute("aria-multiselectable", "static body too");
    });
  });

  module("customizations and bridge", function (nested) {
    setupLegacyBridgeCallbacks(nested);

    test("DSelectList applies a select-customizations spec for its kind", async function (assert) {
      withPluginApi((api) => {
        api.registerValueTransformer(
          "select-customizations",
          ({ value: selects }) =>
            selects.forKind("test-list", (spec) =>
              spec.content((items) => [...items, { id: 99, name: "Extra" }])
            )
        );
      });
      const held = tracked([]);
      const setHeld = (next) => (held.value = next);
      await render(
        <template>
          <DSelectList
            @kind="test-list"
            @onChange={{setHeld}}
            @options={{FRUIT}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          />
        </template>
      );

      assert.true(rowNames().includes("Extra"), "the customization applied");
    });

    test("DSelectList hands the legacy bridge its root on every call", async function (assert) {
      const elements = [];
      withPluginApi((api) => {
        api.modifySelectKit("test-list").appendContent((selectKit) => {
          elements.push(selectKit.element);
        });
      });
      const held = tracked([]);
      const setHeld = (next) => (held.value = next);
      await render(
        <template>
          <section class="test-host">
            <DSelectList
              @kind="test-list"
              @onChange={{setHeld}}
              @options={{FRUIT}}
              @texts={{hash ariaLabel="Fruit"}}
              @value={{held.value}}
            />
          </section>
        </template>
      );
      await focus(input());
      await type("a");

      assert.true(elements.length > 1, "the bridge ran more than once");
      assert.true(
        elements.every((element) => element === root()),
        "every call, the first included, received the root"
      );
      assert.true(
        !!elements[0]?.closest(".test-host"),
        "closest() from the root reaches an ancestor"
      );
    });

    test("DSelectList refuses bridge mutations while locked", async function (assert) {
      let bridge;
      withPluginApi((api) => {
        api.modifySelectKit("test-list").appendContent((selectKit) => {
          bridge = selectKit;
        });
      });
      const held = tracked([]);
      const onChange = sinon.spy();
      await render(
        <template>
          <DSelectList
            @disabled={{true}}
            @kind="test-list"
            @onChange={{onChange}}
            @options={{FRUIT}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          />
        </template>
      );

      bridge.selectKit.select(2);
      await settled();
      assert.false(onChange.called, "the locked select ignored the bridge");
    });
  });
});
