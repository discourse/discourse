import { tracked } from "@glimmer/tracking";
import {
  click,
  fillIn,
  find,
  findAll,
  render,
  settled,
  triggerKeyEvent,
  waitFor,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { forceMobile } from "discourse/lib/mobile";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import {
  DefaultHost,
  Host,
  ITEMS,
} from "discourse/tests/helpers/ui-kit/select/d-select-hosts";
import DSelect from "discourse/ui-kit/select/d-select";
import { selectOption } from "discourse/ui-kit/select/select-engine";

module(
  "Integration | ui-kit | select | DSelect | test hooks",
  function (hooks) {
    setupRenderingTest(hooks);

    function option(text) {
      return findAll("[role='option']").find(
        (element) => element.textContent.trim() === text
      );
    }

    test("options carry their value and name", async function (assert) {
      await render(<template><DSelect @options={{ITEMS}} /></template>);
      await click("[role='combobox']");

      assert
        .dom(option("Banana"))
        .hasAttribute("data-value", "2", "the value is the id as a string")
        .hasAttribute("data-name", "Banana", "the name is the label");
      assert.deepEqual(
        findAll("[role='option']").map((element) => element.dataset.value),
        ["1", "2", "3"],
        "every option carries one"
      );
    });

    test("the none row has an empty value", async function (assert) {
      await render(
        <template>
          <DSelect
            @noneOption={{true}}
            @options={{ITEMS}}
            @texts={{hash noneLabel="None"}}
          />
        </template>
      );
      await click("[role='combobox']");

      assert
        .dom("[role='option'].--none")
        .hasAttribute("data-value", "")
        .hasAttribute("data-name", "None");
    });

    test("a create row carries the typed text as its value", async function (assert) {
      await render(
        <template>
          <DSelect
            @allowCreate={{true}}
            @createOption={{createTyped}}
            @options={{ITEMS}}
          />
        </template>
      );
      await click("[role='combobox']");
      await fillIn("[role='combobox']", "kiwi");

      assert
        .dom("[role='option'].--create")
        .hasAttribute("data-value", "kiwi")
        .hasAttribute("data-name", "kiwi");
    });

    test("the root carries the held value and name", async function (assert) {
      await render(
        <template>
          <div class="held"><DSelect @options={{ITEMS}} @value={{2}} /></div>
          <div class="empty"><DSelect @options={{ITEMS}} /></div>
        </template>
      );

      assert
        .dom(".held .d-select")
        .hasAttribute("data-value", "2")
        .hasAttribute("data-name", "Banana");
      assert
        .dom(".empty .d-select")
        .hasAttribute("data-value", "", "nothing held reads as empty")
        .hasAttribute("data-name", "");
    });

    test("a multi-select root and its chips carry the held values", async function (assert) {
      const held = [1, 3];

      await render(
        <template>
          <DSelect @multiple={{true}} @options={{ITEMS}} @value={{held}} />
        </template>
      );

      assert
        .dom(".d-select")
        .hasAttribute("data-value", "1,3", "ids joined with commas")
        .hasAttribute("data-name", "Apple,Cherry pie", "labels joined too");
      assert.deepEqual(
        findAll(".d-select__chip").map((chip) => [
          chip.dataset.value,
          chip.dataset.name,
        ]),
        [
          ["1", "Apple"],
          ["3", "Cherry pie"],
        ],
        "each chip carries its own value and name"
      );
    });

    test("an unresolved held id keeps its id and fallback name", async function (assert) {
      const createUnresolvedRecord = (value) => ({
        id: value,
        name: `Missing ${value}`,
      });

      await render(
        <template>
          <DSelect
            @createUnresolvedRecord={{createUnresolvedRecord}}
            @options={{ITEMS}}
            @value={{99}}
            @variant="static"
          />
        </template>
      );

      assert
        .dom(".d-select")
        .hasAttribute("data-value", "99")
        .hasAttribute("data-name", "Missing 99");
    });

    test("the root's hooks follow the value", async function (assert) {
      const held = tracked(1);

      await render(
        <template>
          <DSelect @options={{ITEMS}} @value={{held.value}} />
        </template>
      );
      assert.dom(".d-select").hasAttribute("data-value", "1");

      held.value = 3;
      await settled();
      assert
        .dom(".d-select")
        .hasAttribute("data-value", "3")
        .hasAttribute("data-name", "Cherry pie");
    });

    test("the root and its panel share a link that is unique per select", async function (assert) {
      await render(
        <template>
          <div class="first"><DSelect @options={{ITEMS}} /></div>
          <div class="second"><DSelect @options={{ITEMS}} /></div>
        </template>
      );
      const first = find(".first .d-select").dataset.selectId;
      const second = find(".second .d-select").dataset.selectId;

      assert.true(!!first, "the root carries a link while closed");
      assert.notStrictEqual(first, second, "each select has its own");
      assert
        .dom(".d-select__panel")
        .doesNotExist("no panel is mounted while closed");

      await click(".first [role='combobox']");
      assert
        .dom(`.d-select__panel[data-select-id='${first}']`)
        .exists("the open panel carries the same link");
    });

    test("the panel carries the link in its empty, error and below-minimum states", async function (assert) {
      const failing = () => Promise.reject(new Error("load failed"));

      await render(
        <template>
          <div class="empty"><DSelect @options={{ITEMS}} /></div>
          <div class="error">
            <DSelect @debounce={{false}} @load={{failing}} @variant="button" />
          </div>
          <div class="minimum"><DSelect
              @minChars={{2}}
              @options={{ITEMS}}
            /></div>
        </template>
      );

      for (const [host, open] of [
        [
          "empty",
          async () => {
            await click(".empty [role='combobox']");
            await fillIn(".empty [role='combobox']", "zzz");
          },
        ],
        ["error", () => click(".error .d-select__trigger")],
        ["minimum", () => click(".minimum [role='combobox']")],
      ]) {
        await open();
        const link = find(`.${host} .d-select`).dataset.selectId;
        assert
          .dom(`.d-select__panel[data-select-id='${link}']`)
          .exists(`the ${host} panel carries the link`);
      }
    });

    test("the mobile modal's panel carries the link", async function (assert) {
      forceMobile();

      await render(<template><DSelect @options={{ITEMS}} /></template>);
      await click(".d-select__trigger");
      const link = find(".d-select").dataset.selectId;

      assert
        .dom(`.d-select__panel[data-select-id='${link}']`)
        .exists("the panel inside the modal carries the link");
    });

    test("custom fields preserve falsy ids and labels across options, chips and the root", async function (assert) {
      const items = [
        { key: 0, title: "Zero" },
        { key: false, title: "False" },
      ];
      const held = tracked([false, 0]);

      await render(
        <template>
          <DSelect
            @labelField="title"
            @multiple={{true}}
            @options={{items}}
            @value={{held.value}}
            @valueField="key"
          />
        </template>
      );

      assert
        .dom(".d-select")
        .hasAttribute("data-value", "false,0", "held order is preserved");
      assert
        .dom(".d-select")
        .hasAttribute(
          "data-name",
          "False,Zero",
          "custom labels follow held order"
        );
      assert.deepEqual(
        findAll(".d-select__chip").map((chip) => [
          chip.dataset.value,
          chip.dataset.name,
        ]),
        [
          ["false", "False"],
          ["0", "Zero"],
        ],
        "chips use the configured fields"
      );
      await click("[role='combobox']");
      assert.deepEqual(
        findAll("[role='option']").map((row) => [
          row.dataset.value,
          row.dataset.name,
        ]),
        [
          ["0", "Zero"],
          ["false", "False"],
        ],
        "option hooks stringify falsy ids"
      );

      held.value = [0, false];
      await settled();
      assert
        .dom(".d-select")
        .hasAttribute("data-value", "0,false", "reordering updates the ids");
      assert
        .dom(".d-select")
        .hasAttribute(
          "data-name",
          "Zero,False",
          "reordering updates the names"
        );
      held.value = [];
      await settled();
      assert
        .dom(".d-select")
        .hasAttribute(
          "data-value",
          "",
          "empty multi retains its value attribute"
        );
      assert
        .dom(".d-select")
        .hasAttribute(
          "data-name",
          "",
          "empty multi retains its name attribute"
        );
    });

    test("synchronous fallbacks and late value items share the selection label", async function (assert) {
      const items = tracked([]);
      const resolveValues = sinon.spy(() => []);
      const createUnresolvedRecord = (id) => ({ id, name: `Missing ${id}` });
      const held = [99, 1];

      await render(
        <template>
          <DSelect
            @createUnresolvedRecord={{createUnresolvedRecord}}
            @multiple={{true}}
            @options={{ITEMS}}
            @resolveValues={{resolveValues}}
            @value={{held}}
            @valueRecords={{items.value}}
          />
        </template>
      );
      assert
        .dom(".d-select")
        .hasAttribute("data-value", "99,1", "unresolved ids stay held");
      assert
        .dom(".d-select")
        .hasAttribute(
          "data-name",
          "Missing 99,Apple",
          "the root reads the synchronous fallback"
        );
      assert
        .dom(".d-select__chip")
        .hasAttribute(
          "data-name",
          "Missing 99",
          "the unresolved chip shares its label"
        );
      assert.strictEqual(
        resolveValues.callCount,
        1,
        "root hooks do not resolve a second time"
      );

      items.value = [{ id: 99, name: "Found" }];
      await settled();
      assert
        .dom(".d-select")
        .hasAttribute(
          "data-name",
          "Found,Apple",
          "late value items update the root"
        );
      assert
        .dom(".d-select__chip")
        .hasAttribute("data-name", "Found", "late value items update the chip");
      assert.strictEqual(
        resolveValues.callCount,
        1,
        "late labels require no extra resolver call"
      );
    });

    test("async labels update hooks without extra resolution and skeleton chips have no item hooks", async function (assert) {
      let complete;
      const response = new Promise((resolve) => {
        complete = resolve;
      });
      const resolveValues = sinon.spy(() => response);
      const rendering = render(
        <template>
          <DSelect
            @multiple={{true}}
            @resolveValues={{resolveValues}}
            @value={{array 7 8}}
          />
        </template>
      );
      try {
        await waitFor(".d-select__chip .d-skeleton");
        assert
          .dom(".d-select")
          .hasAttribute("data-value", "7,8", "pending ids remain available");
        assert
          .dom(".d-select__chip")
          .exists({ count: 2 }, "pending selections render skeleton chips");
        assert
          .dom(".d-select__chip[data-value]")
          .doesNotExist("skeletons have no value hook");
        assert
          .dom(".d-select__chip[data-name]")
          .doesNotExist("skeletons have no name hook");
        assert.strictEqual(
          resolveValues.callCount,
          1,
          "only the trigger starts resolution"
        );
      } finally {
        complete([
          { id: 8, name: "Eight" },
          { id: 7, name: "Seven" },
        ]);
        await rendering;
      }
      assert
        .dom(".d-select")
        .hasAttribute(
          "data-name",
          "Seven,Eight",
          "async labels follow held order"
        );
      assert.deepEqual(
        findAll(".d-select__chip").map((chip) => [
          chip.dataset.value,
          chip.dataset.name,
        ]),
        [
          ["7", "Seven"],
          ["8", "Eight"],
        ],
        "resolved chips carry item hooks"
      );
      await click("[role='combobox']");
      assert.strictEqual(
        resolveValues.callCount,
        1,
        "opening does not refetch labels for hooks"
      );
    });

    test("default unresolved labels match the displayed selection", async function (assert) {
      await render(
        <template>
          <DSelect @options={{ITEMS}} @value={{99}} @variant="static" />
        </template>
      );
      assert
        .dom(".d-select")
        .hasAttribute(
          "data-name",
          find(".d-select__unresolved").textContent.trim(),
          "the default fallback uses the engine selection label"
        );
    });

    test("the panel link survives closing, reopening and loading", async function (assert) {
      let complete;
      const load = sinon.stub();
      load.onFirstCall().returns(
        new Promise((resolve) => {
          complete = resolve;
        })
      );
      load.returns([]);
      await render(
        <template>
          <DSelect @debounce={{false}} @load={{load}} @variant="button" />
        </template>
      );
      const link = find(".d-select").dataset.selectId;
      const opening = click(".d-select__trigger");
      try {
        await waitFor(".d-select__skeleton");
        assert
          .dom(".d-select__panel")
          .hasAttribute(
            "data-select-id",
            link,
            "the loading panel has the root link"
          );
      } finally {
        complete([]);
        await opening;
      }
      await triggerKeyEvent(".d-select__filter", "keydown", "Escape");
      assert.dom(".d-select__panel").doesNotExist("closing unmounts the panel");
      assert
        .dom(".d-select")
        .hasAttribute(
          "data-select-id",
          link,
          "closing preserves root identity"
        );
      await click(".d-select__trigger");
      assert
        .dom(".d-select__panel")
        .hasAttribute(
          "data-select-id",
          link,
          "reopening preserves the panel link"
        );
    });
  }
);
module(
  "Integration | ui-kit | select | DSelect | test helpers",
  function (hooks) {
    setupRenderingTest(hooks);

    /** Runs `check` with the assert context's results captured instead of recorded. */
    function captured(assert, check) {
      const results = [];
      const original = assert.pushResult;
      assert.pushResult = (result) => results.push(result);
      try {
        check();
      } finally {
        assert.pushResult = original;
      }
      return results;
    }

    const SECTIONED = [
      { id: 1, name: "Apple", section: "fruit" },
      { id: 2, name: "Beet", section: "root" },
      { id: 3, name: "Cherry pie", section: "fruit" },
    ];

    module("actions", function () {
      test("open and close a typeahead, button and static select", async function (assert) {
        for (const variant of ["typeahead", "button", "static"]) {
          await render(
            <template>
              <DSelect @options={{ITEMS}} @variant={{variant}} />
            </template>
          );
          const select = dSelect(".d-select");

          await select.open();
          assert
            .dom("[role='listbox']")
            .exists(`${variant}: open shows the list`);
          assert
            .dom(".d-select")
            .hasAttribute("aria-expanded", "true", `${variant}: expanded`);

          await select.close();
          assert
            .dom("[role='listbox']")
            .doesNotExist(`${variant}: close hides it`);
          assert
            .dom(".d-select")
            .hasAttribute("aria-expanded", "false", `${variant}: collapsed`);
        }
      });

      test("select picks a row by value, scoped to its own select", async function (assert) {
        const first = sinon.spy();
        const second = sinon.spy();

        await render(
          <template>
            <div class="first">
              <DSelect @onChange={{first}} @options={{ITEMS}} />
            </div>
            <div class="second">
              <DSelect @onChange={{second}} @options={{ITEMS}} />
            </div>
          </template>
        );

        await dSelect(".second .d-select").select(3);

        assert.true(second.calledOnceWith(3), "the second select changed");
        assert.false(first.called, "the first did not");
      });

      test("selectByName and selectByIndex", async function (assert) {
        const onChange = sinon.spy();
        const groupHeader = (key) => key;

        await render(
          <template>
            <DSelect
              @groupBy="section"
              @groupHeader={{groupHeader}}
              @onChange={{onChange}}
              @options={{SECTIONED}}
            />
          </template>
        );
        const select = dSelect(".d-select");

        await select.selectByName("Beet");
        assert.strictEqual(onChange.lastCall.args[0], 2, "by name");

        await select.selectByIndex(1);
        assert.strictEqual(
          onChange.lastCall.args[0],
          3,
          "by option index, skipping group headers"
        );
        assert
          .dom(".d-select")
          .doesNotHaveAttribute(
            "data-selection-removal",
            "a single select has no chip to remove"
          );
        await assert.rejects(
          select.remove(3),
          /unknown selection removal model/,
          "removal by value has nothing to press"
        );
      });

      test("search replaces a typeahead's held label instead of appending to it", async function (assert) {
        await render(<template><Host @value={{2}} /></template>);
        const select = dSelect(".d-select");

        await select.search("cher");

        assert.deepEqual(
          findAll("[role='option']").map((option) => option.dataset.value),
          ["3"],
          "only the typed query filters the list"
        );
      });

      test("search uses the panel filter on a button select", async function (assert) {
        await render(
          <template><DSelect @options={{ITEMS}} @variant="button" /></template>
        );

        await dSelect(".d-select").search("ban");

        assert.dom(".d-select__filter").hasValue("ban");
        assert.deepEqual(
          findAll("[role='option']").map((option) => option.dataset.value),
          ["2"]
        );
      });

      test("actions work in the mobile modal", async function (assert) {
        forceMobile();
        const onChange = sinon.spy();

        await render(
          <template>
            <DSelect @onChange={{onChange}} @options={{ITEMS}} />
          </template>
        );
        const select = dSelect(".d-select");

        await select.search("ban");
        await select.select(2);

        assert.true(onChange.calledOnceWith(2));
      });

      test("a typeahead resolves from the id on its input, and an element works as a root", async function (assert) {
        await render(
          <template>
            <DSelect @id="fruit-picker" @options={{ITEMS}} @value={{2}} />
          </template>
        );

        assert.strictEqual(
          dSelect("#fruit-picker").element(),
          find(".d-select"),
          "the id on the inner input resolves to the select"
        );
        assert.strictEqual(
          dSelect(find(".d-select")).element(),
          find(".d-select"),
          "an element is used as is"
        );
      });
    });

    module("assertions", function () {
      test("selection checks pass on the held state", async function (assert) {
        await render(
          <template>
            <div class="held"><DSelect @options={{ITEMS}} @value={{2}} /></div>
            <div class="empty">
              <DSelect @options={{ITEMS}} @variant="button" />
            </div>
          </template>
        );

        assert.dSelect(".held .d-select").hasValue("2");
        assert.dSelect(".held .d-select").hasName("Banana");
        assert.dSelect(".held .d-select").hasLabel("Banana");
        assert.dSelect(".empty .d-select").hasNoSelection();
      });

      test("selection checks fail with a message that names the select", async function (assert) {
        await render(
          <template><DSelect @options={{ITEMS}} @value={{2}} /></template>
        );

        const results = captured(assert, () => {
          assert.dSelect(".d-select").hasValue("3");
          assert.dSelect(".d-select").hasName("Cherry pie");
          assert.dSelect(".d-select").hasLabel("Cherry pie");
          assert.dSelect(".d-select").hasNoSelection();
        });

        assert.strictEqual(results.length, 4, "each check records one result");
        for (const result of results) {
          assert.false(result.result, `fails: ${result.message}`);
          assert.true(
            result.message.includes(".d-select"),
            `names the select: ${result.message}`
          );
        }
      });

      test("option checks read the open panel", async function (assert) {
        const items = [
          ...ITEMS,
          selectOption({ id: 4, name: "Durian" }, { disabled: true }),
        ];

        await render(
          <template><DSelect @options={{items}} @value={{2}} /></template>
        );
        await dSelect(".d-select").open();

        assert.dSelect(".d-select").hasOption(1);
        assert.dSelect(".d-select").hasNoOption(9);
        assert.dSelect(".d-select").hasOptionName("Cherry pie");
        assert.dSelect(".d-select").hasSelectedOption(2);
        assert.dSelect(".d-select").hasDisabledOption(4);
        assert.dSelect(".d-select").hasOptions([1, 2, 3, 4]);

        const results = captured(assert, () => {
          assert.dSelect(".d-select").hasOption(9);
          assert.dSelect(".d-select").hasNoOption(1);
          assert.dSelect(".d-select").hasOptionName("Kiwi");
          assert.dSelect(".d-select").hasSelectedOption(1);
          assert.dSelect(".d-select").hasDisabledOption(1);
          assert.dSelect(".d-select").hasOptions([1, 2, 3]);
        });
        assert.deepEqual(
          results.map((result) => result.result),
          [false, false, false, false, false, false],
          "each wrong expectation fails"
        );
      });

      test("state checks", async function (assert) {
        await render(
          <template>
            <div class="locked">
              <DSelect @disabled={{true}} @options={{ITEMS}} />
            </div>
            <div class="clearable">
              <DSelect
                @clearMode="button"
                @options={{ITEMS}}
                @value={{1}}
                @variant="static"
              />
            </div>
          </template>
        );

        assert.dSelect(".locked .d-select").isDisabled();
        assert.dSelect(".locked .d-select").isClosed();
        assert.dSelect(".clearable .d-select").hasClear();

        await dSelect(".clearable .d-select").open();
        assert.dSelect(".clearable .d-select").isOpen();

        const results = captured(assert, () => {
          assert.dSelect(".clearable .d-select").isDisabled();
          assert.dSelect(".clearable .d-select").isClosed();
          assert.dSelect(".locked .d-select").isOpen();
          assert.dSelect(".locked .d-select").hasClear();
        });
        assert.deepEqual(
          results.map((result) => result.result),
          [false, false, false, false],
          "each wrong expectation fails"
        );
      });
    });

    test("repeated open and close are harmless for typeahead, button and static", async function (assert) {
      for (const variant of ["typeahead", "button", "static"]) {
        await render(
          <template>
            <DSelect @options={{ITEMS}} @variant={{variant}} />
          </template>
        );
        const select = dSelect();
        await select.close();
        await select.open();
        await select.open();
        assert.dSelect().isOpen(`${variant}: open`);
        await select.close();
        await select.close();
        assert.dSelect().isClosed(`${variant}: closed`);
      }
    });

    test("close works on mobile", async function (assert) {
      forceMobile();
      await render(
        <template><DSelect @options={{ITEMS}} @value={{2}} /></template>
      );
      const select = dSelect();
      assert.dSelect().hasLabel("Banana");
      await select.search("ban");
      assert.dSelect().hasOptions([2]);
      await select.close();
      assert.dSelect().isClosed();
      assert.dom(".d-select__panel").doesNotExist("the modal panel unmounts");
    });

    test("every closed option check records one named failure", async function (assert) {
      await render(<template><DSelect @options={{ITEMS}} /></template>);
      const results = captured(assert, () => {
        const select = assert.dSelect(find(".d-select"));
        select.hasOption(1);
        select.hasNoOption(9);
        select.hasOptionName("Apple");
        select.hasSelectedOption(1);
        select.hasDisabledOption(1);
        select.hasOptions([]);
      });
      assert.strictEqual(results.length, 6, "one result per check");
      for (const result of results) {
        assert.false(
          result.result,
          "closed checks fail even for absence or an empty list"
        );
        assert.true(
          /closed/i.test(result.message),
          "the message explains the closed state"
        );
        assert.true(
          result.message.includes("d-select"),
          "the message describes the element"
        );
      }
      assert.dom(".d-select__panel").doesNotExist("no check opened the select");
      assert.dom("[role='listbox']").doesNotExist("and no list is shown");
    });

    test("hook matching accepts CSS punctuation and reads visible button labels", async function (assert) {
      const value = 'a"[b]\\c';
      const name = 'A "quoted" [label]';
      const items = [
        { id: value, name },
        { id: 2, name: "Other" },
      ];
      await render(
        <template>
          <DefaultHost @options={{items}} @value={{value}} @variant="button" />
        </template>
      );
      assert.dSelect().hasValue(value);
      assert.dSelect().hasName(name);
      assert.dSelect().hasLabel(name);
      await dSelect().open();
      assert.dSelect().hasOption(value);
      assert.dSelect().hasOptionName(name);
      await dSelect().select(2);
      assert.dSelect().hasValue("2");
      await dSelect().selectByName(name);
      assert.dSelect().hasValue(value);
      await dSelect().select(2);
      await dSelect().select(value);
      assert.dSelect().hasValue(value);
    });

    test("a closed sibling never borrows the open select's panel", async function (assert) {
      const other = [{ id: 9, name: "Other" }];
      await render(
        <template>
          <div class="first"><DSelect @options={{ITEMS}} /></div>
          <div class="second"><DSelect @options={{other}} /></div>
        </template>
      );
      await dSelect(".first .d-select").open();
      assert.dSelect(".first .d-select").hasOptions([1, 2, 3]);
      await dSelect(".second .d-select").open();
      assert.dSelect(".second .d-select").hasOptions([9]);
      assert
        .dom(".first .d-select")
        .hasAttribute(
          "aria-expanded",
          "false",
          "clicking the sibling dismisses the first select"
        );
      const results = captured(assert, () =>
        assert.dSelect(".first .d-select").hasOptions([9])
      );
      assert.strictEqual(results.length, 1, "one failed check is recorded");
      assert.false(
        results[0].result,
        "the sibling's options cannot satisfy the check"
      );
      assert.true(
        /closed/i.test(results[0].message),
        "the missing linked panel means closed"
      );
    });

    test("labels read custom visible content rather than the name hook", async function (assert) {
      await render(
        <template>
          <DSelect @options={{ITEMS}} @value={{2}} @variant="button">
            <:selection>Chosen fruit</:selection>
          </DSelect>
        </template>
      );
      assert.dSelect().hasName("Banana");
      assert.dSelect().hasLabel("Chosen fruit");
    });
  }
);
/** A create item named only by the typed text; the engine supplies the "Create" wording. */
const createTyped = (filter) => ({ id: filter, name: filter });
