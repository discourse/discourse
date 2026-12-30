import { tracked } from "@glimmer/tracking";
import { concat } from "@ember/helper";
import {
  blur,
  click,
  fillIn,
  find,
  focus,
  render,
  settled,
  triggerKeyEvent,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { forceMobile } from "discourse/lib/mobile";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import {
  activeRow,
  chips,
  FRUIT,
  fruitLoader,
  gatedLoader,
  input,
  listbox,
  moveFocusNow,
  renderList,
  root,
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

  module("structure", function () {
    test("DSelectList renders in place with no trigger and no popup", async function (assert) {
      const held = tracked([]);
      const load = fruitLoader();
      await renderList(held, { load });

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
      assert
        .dom(listbox())
        .hasAttribute("tabindex", "-1", "the list is out of the tab order");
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
              <span class="custom-empty">No match for
                {{state.appliedFilter}}</span>
            </:empty>
          </DSelectList>
        </template>
      );

      await type("zzzz");

      assert
        .dom(".custom-empty")
        .hasText("No match for zzzz", "the block reads the search it is for");
    });

    test("DSelectList's field is an expanded combo box that ties aria-controls to a rendered listbox", async function (assert) {
      const held = tracked([]);
      const load = fruitLoader();
      await renderList(held, { load });

      assert
        .dom(input())
        .hasAria("expanded", "true", "the list is always shown");
      assert
        .dom(input())
        .hasAria("controls", listbox().id, "controls the rendered listbox");

      await type("zzz");

      assert.dom(listbox()).doesNotExist("no rows, no listbox");
      assert
        .dom(input())
        .doesNotHaveAria("controls", "no reference to a missing listbox");
    });

    test("DSelectList's options are focusable from the start without becoming tab stops", async function (assert) {
      const held = tracked([]);
      const load = fruitLoader();
      await renderList(held, { load });

      const tabIndexes = () =>
        rows().map((row) => row.getAttribute("tabindex"));
      assert.true(rows().length > 1, "the list has options");
      assert.true(
        tabIndexes().every((tabIndex) => tabIndex === "-1"),
        "every option is focusable as it renders"
      );

      await focus(input());
      await triggerKeyEvent(input(), "keydown", "ArrowDown");
      assert.true(
        tabIndexes().every((tabIndex) => tabIndex === "-1"),
        "moving the highlight makes no option a tab stop"
      );
      assert
        .dom(input())
        .isFocused("focus stays on the field that drives the highlight")
        .hasAria("activedescendant", activeRow().id);
    });

    test("DSelectList stays in place when the mobile modal would apply", async function (assert) {
      forceMobile();
      const held = tracked([]);
      const load = fruitLoader();
      await renderList(held, { load });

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

      assert.true(this.announce.calledWith(hint), "focus speaks the hint");

      await blur(input());
      await focus(input());
      assert.strictEqual(
        this.announce.getCalls().filter(({ args }) => args[0] === hint).length,
        2,
        "each time focus comes back"
      );
    });

    test("DSelectList keeps its hint over the rows it belongs to while a search loads", async function (assert) {
      const gated = gatedLoader();
      await render(
        <template>
          <DSelectList
            @load={{gated.load}}
            @texts={{hash ariaLabel="Fruit" typeHint="Pick a fruit"}}
          />
        </template>
      );

      assert.dom(".d-select__type-hint").hasText("Pick a fruit");

      gated.hold();
      await dSelect().search("an", { settle: false });
      assert.dom("[role='option']").exists("the old rows stay while it loads");
      assert
        .dom(".d-select__type-hint")
        .hasText("Pick a fruit", "the hint stays with them");
      await dSelect().waitForLoadingList();
      assert
        .dom(".d-select__skeleton-filler")
        .doesNotExist("a list draws no filler bars");

      gated.release();
      await settled();
      assert
        .dom(".d-select__type-hint")
        .doesNotExist("the typed search's rows have no hint");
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

    test("DSelectList shows held values on the root", async function (assert) {
      const held = tracked([1, 3]);
      await renderList(held, { options: FRUIT });

      assert.dom(root()).hasAttribute("data-value", "1,3");
      assert.dom(root()).hasAttribute("data-name", "Apple,Cherry");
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
      await renderList(held, { maximum: 2, options: FRUIT });

      await focus(input());
      await type("e");
      assert.dom(activeRow()).exists("active below the cap");

      held.value = [1, 2];
      await settled();
      assert.strictEqual(activeRow(), null, "no active row at the cap");
    });

    test("DSelectList keeps focus ownership when a middle chip is removed", async function (assert) {
      const held = tracked([1, 2, 3]);
      await renderList(held, { options: FRUIT });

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

  module("locked", function () {
    test("DSelectList disabled locks the input and rows, multiple or single", async function (assert) {
      for (const multiple of [true, false]) {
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

        assert.dom(input()).isDisabled(`multiple: ${multiple}: input disabled`);
        assert
          .dom(rows()[0])
          .hasAria("disabled", "true", `multiple: ${multiple}: row disabled`);
        await click(rows()[1]);
        assert.false(
          onChange.called,
          `multiple: ${multiple}: a row press changes nothing`
        );
      }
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

    test("the listbox allows one selection and a pick is spoken, as there is no trigger to read it back", async function (assert) {
      const held = tracked(null);
      await renderSingle(held);

      assert.dom(listbox()).doesNotHaveAttribute("aria-multiselectable");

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
  });
});
