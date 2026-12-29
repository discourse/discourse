import { tracked } from "@glimmer/tracking";
import {
  blur,
  click,
  find,
  focus,
  render,
  settled,
  triggerKeyEvent,
  waitFor,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { capabilities } from "discourse/services/capabilities";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { withoutOptionFocusout } from "discourse/tests/helpers/ui-kit/select/d-select-hosts";
import {
  activeRow,
  chipButtons,
  chips,
  dispatched,
  FRUIT,
  fruitLoader,
  input,
  moveFocusNow,
  renderList,
  rows,
  type,
} from "discourse/tests/helpers/ui-kit/select/d-select-list-helpers";
import DSelectList from "discourse/ui-kit/select/d-select-list";
import { i18n } from "discourse-i18n";

module("Integration | ui-kit | select | DSelectList", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.a11y = this.owner.lookup("service:a11y");
    this.announce = sinon.spy(this.a11y, "announce");
  });

  module("panel field", function () {
    /** A list holding Apple and Banana, with a button after it to receive focus. */
    async function renderHeld(held, extra = {}) {
      // With `later`, the parent applies the value only when the test says so.
      const setHeld = (next) =>
        extra.later ? (extra.later.value = next) : (held.value = next);
      await render(
        <template>
          <div dir={{extra.dir}}>
            <DSelectList
              @disabled={{extra.disabled}}
              @hideSelected={{extra.hideSelected}}
              @lockedValues={{extra.lockedValues}}
              @minChars={{extra.minChars}}
              @onChange={{setHeld}}
              @options={{FRUIT}}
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
        .exists({ count: 1 }, "the search field is the list's only combo box");
      assert.true(
        chipButtons().every((button) => button.tabIndex === -1),
        "chips are not Tab stops; the input is the field's only stop"
      );
      for (const chip of chips()) {
        assert.strictEqual(
          chip.offsetHeight,
          chip.querySelector(".d-select__chip-label").offsetHeight,
          `${chip.dataset.name}: the remove target does not stretch the chip`
        );
      }
    });

    // VoiceOver in Safari reads the active option only from a field with the combobox role.
    test("panel field: the search input is an expanded combo box", async function (assert) {
      const held = tracked([]);
      await renderHeld(held);

      assert
        .dom(input())
        .hasAttribute("role", "combobox")
        .hasAttribute("type", "text")
        .hasAttribute("aria-expanded", "true", "the list is always shown");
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
      const held = tracked([1, 2]);
      await renderHeld(held, { disabled: true });

      const buttons = chipButtons();
      assert.true(
        buttons.every(
          (button) => button.getAttribute("aria-disabled") === "true"
        ),
        "chips announce that they are unavailable"
      );
      assert.true(
        buttons.every((button) => !button.disabled),
        "chips stay focusable"
      );
      await focus(buttons[1]);
      await triggerKeyEvent(document.activeElement, "keydown", "Delete");
      await click(buttons[0]);
      assert.deepEqual(held.value, [1, 2], "nothing is removed");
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
        new MouseEvent("mousedown", {
          bubbles: true,
          cancelable: true,
          button: 0,
        })
      );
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

    const others = FRUIT.map((item) => item.id).filter((id) => id !== 2);
    for (const [name, target, query, before, extra] of [
      ["searched pick stays on its row", "2", "an", [], {}],
      [
        "pick below @minChars goes to the search",
        null,
        "an",
        [],
        { minChars: 2 },
      ],
      [
        "pick with @hideSelected goes to the next row",
        "3",
        "",
        [],
        { hideSelected: true },
      ],
      [
        "searched pick with @hideSelected goes to the search",
        null,
        "an",
        [],
        { hideSelected: true },
      ],
      [
        "last pick with @hideSelected goes to the search",
        null,
        "",
        others,
        { hideSelected: true },
      ],
      [
        "last pick with @hideSelected goes to the search when the parent applies it later, with no focusout on removal",
        null,
        "",
        others,
        { hideSelected: true, later: { value: null } },
      ],
    ]) {
      test(`panel field: a touch screen reader's ${name}`, async function (assert) {
        sinon.stub(capabilities, "isIOS").value(true);
        const held = tracked(before);
        await renderHeld(held, extra);

        input().dispatchEvent(
          new MouseEvent("click", {
            bubbles: true,
            cancelable: true,
            detail: 0,
          })
        );
        await focus(input());
        if (query) {
          await type(query);
        }
        // The reader's own cursor moves real focus to the row.
        const row = rows().find((option) => option.dataset.value === "2");
        await focus(row);
        row.dispatchEvent(
          new MouseEvent("click", {
            bubbles: true,
            cancelable: true,
            detail: 0,
          })
        );
        await settled();
        if (extra.later) {
          const restore = withoutOptionFocusout();
          held.value = extra.later.value;
          await settled();
          restore();
        }

        assert.deepEqual(held.value, [...before, 2], "the row is picked");
        assert.dom(input()).hasValue("", "no search is left");
        assert.strictEqual(
          document.activeElement,
          target
            ? rows().find((option) => option.dataset.value === target)
            : input()
        );
      });
    }

    for (const [name, sameRender] of [
      ["for the page before", false],
      ["for another control as", true],
    ]) {
      test(`panel field: focus that leaves a row ${name} a parent applies the value later stays there`, async function (assert) {
        sinon.stub(capabilities, "isIOS").value(true);
        const held = tracked(others);
        const later = { value: null };
        await renderHeld(held, { hideSelected: true, later });
        const outside = document.createElement("button");
        document.querySelector("#ember-testing").append(outside);
        input().dispatchEvent(
          new MouseEvent("click", {
            bubbles: true,
            cancelable: true,
            detail: 0,
          })
        );
        await focus(input());
        const row = rows().find((option) => option.dataset.value === "2");
        await focus(row);
        row.dispatchEvent(
          new MouseEvent("click", {
            bubbles: true,
            cancelable: true,
            detail: 0,
          })
        );
        await settled();
        if (sameRender) {
          held.value = later.value;
          outside.focus();
        } else {
          await blur(row);
          held.value = later.value;
        }
        await settled();

        assert.strictEqual(
          document.activeElement,
          sameRender ? outside : document.body
        );
        outside.remove();
      });
    }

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

    test("panel field: held values resolve one at a time through @resolveValue", async function (assert) {
      const held = tracked([2, 4]);
      const load = fruitLoader();
      const resolveValue = async (id) => FRUIT.find((item) => item.id === id);
      await renderList(held, { load, resolveValue });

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
});
