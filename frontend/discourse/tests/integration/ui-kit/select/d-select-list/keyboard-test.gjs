import { tracked } from "@glimmer/tracking";
import {
  click,
  focus,
  render,
  settled,
  triggerEvent,
  triggerKeyEvent,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import DMenu from "discourse/float-kit/components/d-menu";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import {
  activeRow,
  dispatched,
  FRUIT,
  fruitLoader,
  input,
  renderList,
  rows,
  type,
} from "discourse/tests/helpers/ui-kit/select/d-select-list-helpers";
import DSelectList from "discourse/ui-kit/select/d-select-list";
import { selectOption } from "discourse/ui-kit/select/select-engine";

module("Integration | ui-kit | select | DSelectList", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.a11y = this.owner.lookup("service:a11y");
    this.announce = sinon.spy(this.a11y, "announce");
  });

  module("keyboard and selection", function () {
    test("a multi DSelectList activates a row only with focus and a query", async function (assert) {
      const held = tracked([]);
      const load = fruitLoader();
      await renderList(held, { load });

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
      const load = fruitLoader();
      await renderList(held, { load });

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

    test("DSelectList keeps Enter on a disabled row, or with no results, from submitting a form", async function (assert) {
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

      await type("zzz");
      assert.dom("[role='listbox']").doesNotExist("nothing matches");
      const noResults = new KeyboardEvent("keydown", {
        key: "Enter",
        bubbles: true,
        cancelable: true,
      });
      input().dispatchEvent(noResults);
      assert.true(
        noResults.defaultPrevented,
        "Enter with no results submits no form"
      );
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

  module("escape", function () {
    test("a multi or single DSelectList clears its query on Escape, then leaves Escape to the page", async function (assert) {
      for (const multiple of [true, false]) {
        const name = multiple ? "multi" : "single";
        const held = tracked([]);
        await renderList(held, { multiple, options: FRUIT });

        await focus(input());
        await type("ap");
        const clearing = await dispatched("keydown", () =>
          triggerKeyEvent(input(), "keydown", "Escape")
        );
        assert.true(
          clearing?.defaultPrevented,
          `${name}: Escape is consumed to clear`
        );
        assert.dom(input()).hasValue("", `${name}: the query is cleared`);

        const leaving = await dispatched("keydown", () =>
          triggerKeyEvent(input(), "keydown", "Escape")
        );
        assert.false(
          leaving?.defaultPrevented,
          `${name}: Escape reaches the page unconsumed`
        );
      }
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
      await type("ap");
      await triggerKeyEvent(input(), "keydown", "Escape");
      assert
        .dom(".d-select.--list")
        .doesNotExist("the menu closed, even with a query to clear");
    });
  });

  module("pointer", function () {
    test("DSelectList keeps focus in its search when a row or its text is pressed", async function (assert) {
      const held = tracked([]);
      const load = fruitLoader();
      await renderList(held, { load });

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

      await type("zzz");
      const text = await dispatched("mousedown", () =>
        triggerEvent(".d-select__empty", "mousedown")
      );
      assert.true(
        text?.defaultPrevented,
        "a press on the list's text does not move focus either"
      );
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
});
