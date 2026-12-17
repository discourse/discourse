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
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import discourseLater from "discourse/lib/later";
import { forceMobile } from "discourse/lib/mobile";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import {
  DefaultHost,
  Host,
  ITEMS,
} from "discourse/tests/helpers/ui-kit/select/d-select-hosts";
import { enableVirtualization } from "discourse/ui-kit/-internals/windowing/virtualizer";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import DSelect from "discourse/ui-kit/select/d-select";
import DSelectList from "discourse/ui-kit/select/d-select-list";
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

    module("targeting", function () {
      test("a target matching several selects fails and says how many", async function (assert) {
        await render(
          <template>
            <div class="first"><DSelect @options={{ITEMS}} /></div>
            <div class="second"><DSelect @options={{ITEMS}} /></div>
          </template>
        );

        assert.throws(
          () => dSelect(".d-select"),
          /matches 2 selects/,
          "the driver refuses to guess"
        );
        assert.throws(
          () => assert.dSelect(".d-select"),
          /matches 2 selects/,
          "so do the checks"
        );
        assert.strictEqual(
          dSelect(".second .d-select").root(),
          find(".second .d-select"),
          "a narrower selector picks one"
        );
      });

      test("a driver follows its select when the select is drawn again", async function (assert) {
        const shown = tracked(true);
        const held = tracked(1);
        await render(
          <template>
            {{#if shown.value}}
              <DSelect @options={{ITEMS}} @value={{held.value}} />
            {{/if}}
          </template>
        );
        const select = dSelect();

        shown.value = false;
        await settled();
        held.value = 2;
        shown.value = true;
        await settled();

        assert.true(select.root().isConnected, "it finds the new root");
        assert.dSelect(select).hasValue(2);
      });

      test("byIdentifier finds a select by its identifier, narrowed by within", async function (assert) {
        const first = sinon.spy();
        const second = sinon.spy();

        await render(
          <template>
            <div class="first">
              <DSelect
                @identifier="fruit"
                @onChange={{first}}
                @options={{ITEMS}}
              />
            </div>
            <div class="second">
              <DSelect
                @identifier="fruit"
                @onChange={{second}}
                @options={{ITEMS}}
              />
            </div>
            <DSelectList @identifier="pantry" @options={{ITEMS}} />
          </template>
        );

        assert.throws(
          () => dSelect.byIdentifier("fruit"),
          /matches 2 selects/,
          "a repeated identifier needs a scope"
        );
        assert.throws(
          () => dSelect.byIdentifier("vegetable"),
          /was not found/,
          "an unknown identifier fails"
        );

        await dSelect.byIdentifier("fruit", { within: ".second" }).select(3);
        assert.true(second.calledOnceWith(3), "the scoped select changed");
        assert.false(first.called, "the other did not");

        assert.strictEqual(
          dSelect.byIdentifier("fruit", { within: find(".first") }).root(),
          find(".first .d-select"),
          "within also takes an element"
        );
        assert.strictEqual(
          dSelect.byIdentifier("pantry").root(),
          find(".d-select.--list"),
          "a list is found by its identifier too"
        );
      });

      test("the checks take a driver", async function (assert) {
        await render(
          <template>
            <DSelect @identifier="fruit" @options={{ITEMS}} @value={{2}} />
          </template>
        );
        const fruit = dSelect.byIdentifier("fruit");

        assert.dSelect(fruit).hasValue("2");
        assert.dSelect(fruit).hasName("Banana");

        const results = captured(assert, () =>
          assert.dSelect(fruit).hasValue("3")
        );
        assert.true(
          results[0].message.includes("fruit"),
          "a failure names the identifier"
        );
      });
    });

    module("reads", function () {
      test("options reads every listed row", async function (assert) {
        const items = [
          ...ITEMS,
          selectOption(
            { id: 4, name: "Durian" },
            { description: "Smells strong", disabled: true }
          ),
        ];

        await render(
          <template>
            <DSelect @iconField="icon" @options={{items}} @value={{2}} />
          </template>
        );
        const select = dSelect();

        assert.throws(
          () => select.options(),
          /closed/,
          "a closed select has no rows to read"
        );

        await select.open();
        const rows = select.options();

        assert.deepEqual(
          rows.map((row) => [row.value, row.name, row.label]),
          [
            ["1", "Apple", "Apple"],
            ["2", "Banana", "Banana"],
            ["3", "Cherry pie", "Cherry pie"],
            ["4", "Durian", "Durian"],
          ],
          "values, names and visible labels, in order"
        );
        assert.strictEqual(rows[3].description, "Smells strong");
        assert.strictEqual(rows[0].description, null, "no description");
        assert.deepEqual(
          rows.map((row) => [row.selected, row.disabled, row.kind]),
          [
            [false, false, "option"],
            [true, false, "option"],
            [false, false, "option"],
            [false, true, "option"],
          ],
          "selected, disabled and kind"
        );
        assert.deepEqual(
          rows.map((row) => [row.position, row.setSize]),
          [
            [1, 4],
            [2, 4],
            [3, 4],
            [4, 4],
          ],
          "position in the set"
        );
        assert.strictEqual(
          rows.filter((row) => row.active).length,
          1,
          "exactly one row is active"
        );
        assert.deepEqual(
          select.option(3),
          rows[2],
          "option reads one row by value"
        );
        assert.strictEqual(select.option(9), null, "an unlisted value is null");
      });

      test("root, listbox and optionElement reach the elements behind the reads", async function (assert) {
        await render(
          <template>
            <DSelect
              @noneOption={{true}}
              @options={{ITEMS}}
              @texts={{hash noneLabel="None"}}
              @value={{2}}
            />
          </template>
        );
        const select = dSelect();

        assert.strictEqual(
          select.root(),
          find(".d-select"),
          "the outer element"
        );
        assert.strictEqual(select.value(), "2", "the held value");
        assert.strictEqual(select.name(), "Banana", "the held name");
        assert.throws(
          () => select.optionElement(2),
          /closed/,
          "a closed select has no rows"
        );
        assert.throws(
          () => select.listbox(),
          /listbox/,
          "a closed select has no listbox"
        );

        await select.open();
        assert.dom(select.listbox()).hasAttribute("role", "listbox");
        assert
          .dom(select.optionElement(2))
          .hasText("Banana")
          .hasAttribute("aria-selected", "true");
        assert.dom(select.optionElement("")).hasText("None", "the none row");
        assert.throws(
          () => select.optionElement(9),
          /option with value 9/,
          "an unlisted value fails, so a scoped check never falls back to the page"
        );
      });

      test("combobox fails when no element has the combobox role", async function (assert) {
        await render(
          <template>
            <div class="button"><DSelect
                @options={{ITEMS}}
                @variant="button"
              /></div>
            <div class="typeahead"><DSelect @options={{ITEMS}} /></div>
          </template>
        );

        assert
          .dom(dSelect(".typeahead .d-select").combobox())
          .hasAttribute("role", "combobox");
        assert.throws(
          () => dSelect(".button .d-select").combobox(),
          /no element with the combobox role/,
          "a closed button select's trigger is a button"
        );
      });

      test("searchField finds the field a search types into", async function (assert) {
        await render(
          <template>
            <div class="typeahead"><DSelect @options={{ITEMS}} /></div>
            <div class="button"><DSelect
                @options={{ITEMS}}
                @variant="button"
              /></div>
            <div class="static"><DSelect
                @options={{ITEMS}}
                @variant="static"
              /></div>
            <div class="list"><DSelectList @options={{ITEMS}} /></div>
          </template>
        );
        const button = dSelect(".button .d-select");

        assert
          .dom(dSelect(".typeahead .d-select").searchField())
          .hasAttribute(
            "role",
            "combobox",
            "a typeahead types into its combobox"
          );
        assert
          .dom(dSelect(".list .d-select").searchField())
          .hasAttribute("type", "search", "a list types into its filter");
        assert.throws(
          () => button.searchField(),
          /no search field/,
          "a closed button select has none yet"
        );
        assert.throws(
          () => dSelect(".static .d-select").searchField(),
          /no search field/,
          "a static select has none"
        );

        await button.search("ban");
        assert
          .dom(button.searchField())
          .hasValue("ban", "an open button select types into its panel")
          .hasAttribute("type", "search");
      });

      test("chipElement reaches a held chip on the surface that shows it", async function (assert) {
        await render(
          <template>
            <div class="trigger"><DSelect
                @multiple={{true}}
                @options={{ITEMS}}
                @value={{array 1 3}}
              /></div>
            <div class="strip"><DSelect
                @hideSelected={{true}}
                @maxVisibleChips={{1}}
                @multiple={{true}}
                @options={{ITEMS}}
                @value={{array 2 3}}
                @variant="static"
              /></div>
          </template>
        );
        const trigger = dSelect(".trigger .d-select");
        const strip = dSelect(".strip .d-select");

        assert
          .dom(trigger.chipElement(3))
          .hasAttribute("data-value", "3")
          .includesText("Cherry pie");
        assert.throws(
          () => trigger.chipElement(2),
          /holds no chip with value 2/,
          "a value the select doesn't hold has no chip"
        );

        await strip.open();
        assert
          .dom(strip.chipElement(3))
          .includesText("Cherry pie", "an open strip shows chips past the cap");
      });

      test("options marks the none and create rows", async function (assert) {
        await render(
          <template>
            <DSelect
              @allowCreate={{true}}
              @createOption={{createTyped}}
              @noneOption={{true}}
              @options={{ITEMS}}
              @texts={{hash noneLabel="None"}}
            />
          </template>
        );
        const select = dSelect();

        await select.open();
        assert.strictEqual(select.options()[0].kind, "none");

        await select.search("kiwi");
        assert.deepEqual(
          select.options().map((row) => [row.kind, row.value]),
          [["create", "kiwi"]],
          "the create row carries the typed text"
        );
      });

      test("chips reads the held chips", async function (assert) {
        await render(
          <template>
            <div class="trigger">
              <DSelect
                @lockedValues={{array 1}}
                @multiple={{true}}
                @options={{ITEMS}}
                @value={{array 1 3}}
              />
            </div>
            <div class="strip">
              <DSelect
                @hideSelected={{true}}
                @maxVisibleChips={{1}}
                @multiple={{true}}
                @options={{ITEMS}}
                @value={{array 2 3}}
                @variant="static"
              />
            </div>
          </template>
        );
        const strip = dSelect(".strip .d-select");

        await strip.open();
        assert.deepEqual(
          strip.chips().map((chip) => chip.label),
          ["Banana", "Cherry pie"],
          "an open static select reads every chip in its strip, past the trigger's cap"
        );

        assert.deepEqual(dSelect(".trigger .d-select").chips(), [
          { value: "1", name: "Apple", label: "Apple", locked: true },
          {
            value: "3",
            name: "Cherry pie",
            label: "Cherry pie",
            locked: false,
          },
        ]);
      });

      test("query, placeholder, accessible name, value and name", async function (assert) {
        await render(
          <template>
            <DSelect
              @options={{ITEMS}}
              @texts={{hash ariaLabel="Fruit" placeholder="Pick a fruit"}}
            />
          </template>
        );
        const select = dSelect();

        assert.strictEqual(select.placeholder(), "Pick a fruit");
        assert.strictEqual(select.accessibleName(), "Fruit");
        assert.strictEqual(select.query(), "", "nothing typed yet");
        assert.strictEqual(select.value(), "", "nothing held yet");
        assert.strictEqual(select.name(), "");

        await select.search("che");
        assert.strictEqual(select.query(), "che");
      });

      test("the accessible name follows the app's corrections", async function (assert) {
        await render(
          <template>
            <div inert>
              <DSelect @options={{ITEMS}} @texts={{hash ariaLabel="Fruit"}} />
            </div>
          </template>
        );

        assert.strictEqual(
          dSelect().accessibleName(),
          "",
          "an inert control has no name"
        );
      });
    });

    module("actions", function () {
      test("selectNone, selectCreate, selectByText and removeByName", async function (assert) {
        const onChange = sinon.spy();

        await render(
          <template>
            <DSelect
              @allowCreate={{true}}
              @createOption={{createTyped}}
              @noneOption={{true}}
              @onChange={{onChange}}
              @options={{ITEMS}}
              @texts={{hash noneLabel="None"}}
              @value={{2}}
            />
          </template>
        );
        const select = dSelect();

        await select.selectByText("Cherry pie");
        assert.true(onChange.lastCall.calledWith(3), "picked by visible text");

        await select.selectNone();
        assert.true(onChange.lastCall.calledWith(null), "picked the none row");

        await select.selectCreate("kiwi");
        assert.strictEqual(
          onChange.lastCall.args[0],
          "kiwi",
          "created from the typed text"
        );

        await assert.rejects(
          select.selectByText("Kiwi pie"),
          /text Kiwi pie was not found/,
          "an unlisted text fails"
        );
        await select.close();

        await render(<template><DSelect @options={{ITEMS}} /></template>);
        await assert.rejects(
          dSelect().selectNone(),
          /none row was not found/,
          "a select without a none row fails"
        );
        await assert.rejects(
          dSelect().selectCreate(),
          /create row was not found/,
          "a select that can't create fails"
        );
      });

      test("remove and removeByName refuse a locked value on every surface", async function (assert) {
        const changes = {};
        const onChange = (surface) => (value) => (changes[surface] = value);

        await render(
          <template>
            <div class="trigger-chips"><DSelect
                @lockedValues={{array 1}}
                @multiple={{true}}
                @onChange={{onChange "trigger-chips"}}
                @options={{ITEMS}}
                @value={{array 1 3}}
              /></div>
            <div class="strip"><DSelect
                @hideSelected={{true}}
                @lockedValues={{array 1}}
                @multiple={{true}}
                @onChange={{onChange "strip"}}
                @options={{ITEMS}}
                @value={{array 1 3}}
                @variant="static"
              /></div>
            <div class="panel-chips"><DSelect
                @lockedValues={{array 1}}
                @multiple={{true}}
                @onChange={{onChange "panel-chips"}}
                @options={{ITEMS}}
                @panelChips={{true}}
                @value={{array 1 3}}
                @variant="button"
              /></div>
            <div class="selected-rows"><DSelect
                @lockedValues={{array 1}}
                @multiple={{true}}
                @onChange={{onChange "selected-rows"}}
                @options={{ITEMS}}
                @value={{array 1 3}}
                @variant="button"
              /></div>
          </template>
        );

        for (const surface of [
          "trigger-chips",
          "strip",
          "panel-chips",
          "selected-rows",
        ]) {
          const select = dSelect(`.${surface} .d-select`);
          assert
            .dom(select.root())
            .hasAttribute("data-selection-removal", surface);

          await assert.rejects(
            select.remove(1),
            /1 is locked/,
            `${surface}: by value`
          );
          await assert.rejects(
            select.removeByName("Apple"),
            /Apple is locked/,
            `${surface}: by name`
          );
          await select.open();
          assert.dSelect(select).hasLockedValue(1).hasNoLockedValue(3);
          assert.false(surface in changes, `${surface}: nothing was removed`);

          await select.removeByName("Cherry pie");
          assert.deepEqual(changes[surface], [1], `${surface}: unlocked`);
          await select.close();
        }

        const trigger = dSelect(".trigger-chips .d-select");
        trigger
          .chipElement(1)
          .querySelector("button")
          .removeAttribute("aria-disabled");
        const [enabled] = captured(assert, () =>
          assert.dSelect(trigger).hasLockedValue(1)
        );
        assert.false(
          enabled.result,
          "a lock mark on a remove control that is still enabled isn't a lock"
        );
      });

      test("focus moves focus to the select's own input or trigger", async function (assert) {
        await render(
          <template>
            <div class="typeahead"><DSelect @options={{ITEMS}} /></div>
            <div class="static">
              <DSelect @options={{ITEMS}} @variant="static" />
            </div>
          </template>
        );

        for (const scope of [".typeahead", ".static"]) {
          const select = dSelect(`${scope} .d-select`);
          await select.focus();
          assert.strictEqual(
            document.activeElement,
            select.combobox(),
            `${scope} focuses its combobox`
          );
        }
      });

      test("press sends a key to the select's own input", async function (assert) {
        const onChange = sinon.spy();

        await render(
          <template>
            <DSelect @onChange={{onChange}} @options={{ITEMS}} />
          </template>
        );
        const select = dSelect();

        await select.open();
        await select.press("ArrowDown");
        assert.dSelect(select).hasActiveOption(2);
        await select.press("Enter");
        assert.true(onChange.calledOnceWith(2), "Enter picks the active row");
      });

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

      test("search types into a closed typeahead without clicking it", async function (assert) {
        await render(<template><DSelect @options={{ITEMS}} /></template>);
        const select = dSelect();
        let clicks = 0;
        select.root().addEventListener("click", () => clicks++);

        await select.search("ban");

        assert.strictEqual(clicks, 0, "typing alone opens it");
        assert.dSelect(select).isOpen();
        assert.dSelect(select).hasOptions([2]);
      });

      test("search without settling types at once and waits only for the render", async function (assert) {
        const announce = sinon.spy(
          this.owner.lookup("service:a11y"),
          "announce"
        );
        const hintSpoken = () =>
          announce.calledWithMatch(sinon.match(/Keep typing/));
        await render(
          <template><DSelect @minChars={{3}} @options={{ITEMS}} /></template>
        );
        const select = dSelect();

        const typed = select.search("b", { settle: false });
        assert.strictEqual(select.query(), "b", "the text is in the field");
        await typed;
        assert.dSelect(select).hasMessage("minChars", undefined, "it rendered");
        assert.false(hintSpoken(), "the hint's timer hasn't run");

        await settled();
        assert.true(hintSpoken(), "settling runs it");
      });

      test("paste hands its text to the select's parser and settles", async function (assert) {
        const onChange = sinon.spy();
        // Answers on a run-loop timer, which only settling waits for.
        const parsePaste = (text) =>
          new Promise((resolve) =>
            discourseLater(
              () =>
                resolve(
                  text
                    .split("|")
                    .map((name) => ITEMS.find((item) => item.name === name))
                ),
              10
            )
          );
        await render(
          <template>
            <div class="typeahead">
              <DSelect
                @multiple={{true}}
                @onChange={{onChange}}
                @options={{ITEMS}}
                @parsePaste={{parsePaste}}
              />
            </div>
            <div class="button">
              <DSelect
                @multiple={{true}}
                @onChange={{onChange}}
                @options={{ITEMS}}
                @parsePaste={{parsePaste}}
                @variant="button"
              />
            </div>
          </template>
        );

        const event = await dSelect(".typeahead .d-select").paste(
          "Apple|Banana"
        );
        assert.true(event.defaultPrevented, "the select takes the paste");
        assert.deepEqual(onChange.lastCall.args[0], [1, 2]);

        await dSelect(".button .d-select").paste("Banana");
        assert.deepEqual(
          onChange.lastCall.args[0],
          [2],
          "a button select is opened and pasted into its panel's field"
        );
      });

      test("paste without settling pastes at once and waits only for the render", async function (assert) {
        const onChange = sinon.spy();
        let answer;
        const parsePaste = sinon.spy(
          () => new Promise((resolve) => (answer = resolve))
        );
        await render(
          <template>
            <DSelect
              @multiple={{true}}
              @onChange={{onChange}}
              @options={{ITEMS}}
              @parsePaste={{parsePaste}}
            />
          </template>
        );
        const select = dSelect();

        const pasting = select.paste("Apple", { settle: false });
        assert.true(parsePaste.calledOnce, "the parser is asked at once");
        const event = await pasting;
        assert.true(event.defaultPrevented, "the select took the paste");
        assert.dSelect(select).hasPendingUpdate("it rendered");
        assert.true(
          onChange.notCalled,
          "nothing is added before the parser answers"
        );

        answer([ITEMS[0]]);
        await settled();
        assert.deepEqual(onChange.lastCall.args[0], [1]);
      });

      test("an unsettled search or paste needs a search field already there", async function (assert) {
        await render(
          <template><DSelect @options={{ITEMS}} @variant="button" /></template>
        );
        const select = dSelect();

        assert.throws(
          () => select.search("ban", { settle: false }),
          /has no search field/
        );
        assert.throws(
          () => select.paste("Banana", { settle: false }),
          /has no search field/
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
          dSelect("#fruit-picker").root(),
          find(".d-select"),
          "the id on the inner input resolves to the select"
        );
        assert.strictEqual(
          dSelect(find(".d-select")).root(),
          find(".d-select"),
          "an element is used as is"
        );
      });
    });

    module("assertions", function () {
      test("hasLabel fails on a multi-select and points to hasChips", async function (assert) {
        const held = [1];
        for (const variant of ["typeahead", "button"]) {
          await render(
            <template>
              <DSelect
                @multiple={{true}}
                @options={{ITEMS}}
                @value={{held}}
                @variant={{variant}}
              />
            </template>
          );

          const results = captured(assert, () =>
            assert.dSelect().hasLabel("Apple")
          );
          assert.false(results[0].result, `${variant}: no single label`);
          assert.true(
            results[0].message.includes("hasChips"),
            `${variant}: points to hasChips: ${results[0].message}`
          );
        }
      });

      test("absence and whole-list checks fail while a windowed list leaves options unmounted", async function (assert) {
        enableVirtualization();
        const rows = Array.from({ length: 300 }, (_, index) => ({
          id: index + 1,
          name: `Row ${index + 1}`,
        }));
        await render(<template><DSelect @options={{rows}} /></template>);
        await dSelect().open();

        let results = captured(assert, () => assert.dSelect().hasNoOption(250));
        assert.false(results[0].result, "row 250 is listed, just not mounted");
        assert.true(
          results[0].message.includes("windowed"),
          `says why: ${results[0].message}`
        );

        const mounted = dSelect().options();
        results = captured(assert, () => {
          assert.dSelect().hasOptions(mounted.map((row) => row.value));
          assert.dSelect().hasOptionLabels(mounted.map((row) => row.label));
          assert.dSelect().hasGroupHeaders([]);
          assert.dSelect().hasNoGroupHeaders();
          assert.dSelect().hasDividersBefore([]);
          assert.dSelect().hasNoDividers();
          assert.dSelect().hasNoDividerAfter(1);
        });
        assert.deepEqual(
          results.map((result) => [
            result.result,
            result.message.includes("windowed"),
          ]),
          Array(7).fill([false, true]),
          "the mounted rows are not the whole list"
        );

        const viewport = find(".d-select__content .d-virtual-list");
        viewport.scrollTop = viewport.scrollHeight;
        await waitUntil(() => find("[role='option'][data-value='300']"));
        results = captured(assert, () => assert.dSelect().hasNoOption(2));
        assert.false(results[0].result, "scrolled away, row 2 is not mounted");

        await dSelect().search("Row 25");
        assert.dSelect().hasNoOption(300, "a narrowed list proves it");
      });

      test("an absence check holds on a windowed list whose loaded rows all fit", async function (assert) {
        enableVirtualization();
        const load = async () => ({
          options: [
            { id: 1, name: "Apple" },
            { id: 2, name: "Banana" },
          ],
          total: 100,
        });
        await render(<template><DSelect @load={{load}} /></template>);
        await dSelect().open();

        assert
          .dSelect()
          .hasNoOption(3, "every loaded row is mounted, whatever the total");
      });

      test("selection checks pass on the held state", async function (assert) {
        await render(
          <template>
            <div class="held"><DSelect @options={{ITEMS}} @value={{2}} /></div>
            <div class="many">
              <DSelect
                @multiple={{true}}
                @options={{ITEMS}}
                @value={{array 3 1 2}}
              />
            </div>
            <div class="empty">
              <DSelect @options={{ITEMS}} @variant="button" />
            </div>
          </template>
        );

        assert.dSelect(".held .d-select").hasValue("2");
        assert.dSelect(".held .d-select").hasName("Banana");
        assert.dSelect(".held .d-select").hasLabel("Banana");
        assert
          .dSelect(".many .d-select")
          .hasName(
            ["Banana", "Cherry pie", "Apple"],
            "names match in any order, whatever order they are held in"
          );
        assert.dSelect(".empty .d-select").hasNoSelection();

        await dSelect(".empty .d-select").open();
        assert.dSelect(".empty .d-select").hasNoSelectedOption();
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
        assert.dSelect(".d-select").hasNoOptionName("Kiwi");
        assert.dSelect(".d-select").hasNoDisabledOption(1);
        assert.dSelect(".d-select").hasNoSelectedOption(1);
        assert.dSelect(".d-select").hasSelectedOptionName("Banana");
        assert.dSelect(".d-select").hasNoSelectedOptionName("Apple");
        assert.dSelect(".d-select").hasListbox();

        const results = captured(assert, () => {
          assert.dSelect(".d-select").hasOption(9);
          assert.dSelect(".d-select").hasNoOption(1);
          assert.dSelect(".d-select").hasOptionName("Kiwi");
          assert.dSelect(".d-select").hasSelectedOption(1);
          assert.dSelect(".d-select").hasDisabledOption(1);
          assert.dSelect(".d-select").hasOptions([1, 2, 3]);
          assert.dSelect(".d-select").hasNoOptionName("Apple");
          assert.dSelect(".d-select").hasNoDisabledOption(4);
          assert.dSelect(".d-select").hasNoSelectedOption(2);
          assert.dSelect(".d-select").hasNoSelectedOption();
          assert.dSelect(".d-select").hasSelectedOptionName("Apple");
          assert.dSelect(".d-select").hasNoSelectedOptionName("Banana");
          assert.dSelect(".d-select").hasNoListbox();
        });
        assert.deepEqual(
          results.map((result) => result.result),
          Array(13).fill(false),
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
        assert.dSelect(".locked .d-select").hasNoClear();
        assert.dSelect(".locked .d-select").hasNoListbox();
        assert.dSelect(".clearable .d-select").hasClear();
        assert.dSelect(".clearable .d-select").isEnabled();

        await dSelect(".clearable .d-select").open();
        assert.dSelect(".clearable .d-select").isOpen();

        const results = captured(assert, () => {
          assert.dSelect(".clearable .d-select").isDisabled();
          assert.dSelect(".clearable .d-select").isClosed();
          assert.dSelect(".locked .d-select").isOpen();
          assert.dSelect(".locked .d-select").hasClear();
          assert.dSelect(".locked .d-select").isEnabled();
          assert.dSelect(".locked .d-select").hasListbox();
          assert.dSelect(".clearable .d-select").hasNoClear();
        });
        assert.deepEqual(
          results.map((result) => result.result),
          Array(7).fill(false),
          "each wrong expectation fails"
        );
      });

      test("isMultiple and isSingle tell how many values a select holds", async function (assert) {
        await render(
          <template>
            <div class="single"><DSelect @options={{ITEMS}} /></div>
            <div class="multiple"><DSelect
                @multiple={{true}}
                @options={{ITEMS}}
              /></div>
            <div class="single-list"><DSelectList
                @multiple={{false}}
                @options={{ITEMS}}
              /></div>
            <div class="multiple-list"><DSelectList @options={{ITEMS}} /></div>
          </template>
        );

        assert.dSelect(".single .d-select").isSingle();
        assert.dSelect(".multiple .d-select").isMultiple();
        assert.dSelect(".single-list .d-select").isSingle();
        assert.dSelect(".multiple-list .d-select").isMultiple();

        const results = captured(assert, () => {
          assert.dSelect(".single .d-select").isMultiple();
          assert.dSelect(".multiple .d-select").isSingle();
          assert.dSelect(".single-list .d-select").isMultiple();
          assert.dSelect(".multiple-list .d-select").isSingle();
        });
        assert.deepEqual(
          results.map((result) => result.result),
          Array(4).fill(false),
          "each wrong expectation fails"
        );
      });

      test("isDisabled needs the control itself to be disabled", async function (assert) {
        await render(
          <template>
            <div class="button"><DSelect
                @disabled={{true}}
                @options={{ITEMS}}
                @variant="button"
              /></div>
            <div class="styled"><DSelect @options={{ITEMS}} /></div>
          </template>
        );
        assert.dSelect(".button .d-select").isDisabled();

        dSelect(".styled .d-select").root().classList.add("--disabled");
        const results = captured(assert, () =>
          assert.dSelect(".styled .d-select").isDisabled()
        );
        assert.false(results[0].result, "a class alone is not disabled");
      });

      test("isOpen and isClosed agree with aria-expanded", async function (assert) {
        await render(<template><DSelect @options={{ITEMS}} /></template>);
        const select = dSelect();
        await select.open();
        select.combobox().setAttribute("aria-expanded", "false");

        const results = captured(assert, () => {
          assert.dSelect(select).isOpen();
          assert.dSelect(select).isClosed();
        });
        assert.deepEqual(
          results.map((result) => result.result),
          [false, false],
          "a mounted panel that says it is collapsed is neither"
        );
      });

      test("checks for labels, chips, text, the active row and the none and create rows", async function (assert) {
        await render(
          <template>
            <div class="multi">
              <DSelect
                @lockedValues={{array 1}}
                @multiple={{true}}
                @options={{ITEMS}}
                @value={{array 1 3}}
              />
            </div>
            <div class="single">
              <DSelect
                @allowCreate={{true}}
                @createOption={{createTyped}}
                @noneOption={{true}}
                @options={{ITEMS}}
                @texts={{hash noneLabel="None"}}
              />
            </div>
            <div class="plain">
              <DSelect
                @options={{ITEMS}}
                @texts={{hash ariaLabel="Fruit" placeholder="Pick a fruit"}}
              />
            </div>
          </template>
        );
        const multi = dSelect(".multi .d-select");
        const single = dSelect(".single .d-select");
        const plain = dSelect(".plain .d-select");

        assert.dSelect(multi).hasChips([1, 3]);
        assert.dSelect(multi).hasName(["Cherry pie", "Apple"]);
        assert.dSelect(multi).hasLockedValue(1);
        assert.dSelect(multi).hasNoLockedValue(3);
        assert.dSelect(plain).hasPlaceholder("Pick a fruit");
        assert.dSelect(plain).hasAccessibleName("Fruit");

        await single.open();
        assert
          .dSelect(single)
          .hasOptionLabels(["None", "Apple", "Banana", "Cherry pie"]);
        assert.dSelect(single).hasNoneOption().hasNoneOption("None");
        assert.dSelect(single).hasNoCreateOption();
        assert.dSelect(single).hasActiveOption("");
        const [otherNone] = captured(assert, () =>
          assert.dSelect(single).hasNoneOption("Nothing")
        );
        assert.false(otherNone.result, "a none row with another label fails");

        await single.search("kiwi");
        assert.dSelect(single).hasCreateOption("kiwi");
        assert.dSelect(single).hasNoNoneOption();

        const results = captured(assert, () => {
          assert.dSelect(multi).hasChips([1]);
          assert.dSelect(plain).hasPlaceholder("Pick a vegetable");
          assert.dSelect(plain).hasAccessibleName("Vegetable");
          assert.dSelect(single).hasOptionLabels(["Apple"]);
          assert.dSelect(single).hasNoneOption();
          assert.dSelect(single).hasNoCreateOption();
          assert.dSelect(single).hasCreateOption("lime");
          assert.dSelect(single).hasActiveOption(1);
          assert.dSelect(multi).hasName(["Apple"]);
          assert.dSelect(multi).hasLockedValue(3);
          assert.dSelect(multi).hasNoLockedValue(1);
        });
        assert.deepEqual(
          results.map((result) => result.result),
          Array(11).fill(false),
          "each wrong expectation fails"
        );
      });

      test("checks whether a select has a search field", async function (assert) {
        await render(
          <template>
            <div class="typeahead"><DSelect @options={{ITEMS}} /></div>
            <div class="static"><DSelect
                @options={{ITEMS}}
                @variant="static"
              /></div>
          </template>
        );
        const typeahead = dSelect(".typeahead .d-select");
        const fixed = dSelect(".static .d-select");

        assert.dSelect(typeahead).hasSearchField();
        assert.dSelect(fixed).hasNoSearchField();
        const results = captured(assert, () => {
          assert.dSelect(typeahead).hasNoSearchField();
          assert.dSelect(fixed).hasSearchField();
        });
        assert.deepEqual(
          results.map((result) => result.result),
          [false, false],
          "each wrong expectation fails"
        );
      });

      test("checks chips by value and by name", async function (assert) {
        await render(
          <template>
            <DSelect @multiple={{true}} @options={{ITEMS}} @value={{array 1 3}}>
              <:selection as |option|>Fruit: {{option.label}}</:selection>
            </DSelect>
          </template>
        );
        const select = dSelect();

        assert
          .dSelect(select)
          .hasChip(3)
          .hasNoChip(2)
          .hasChipName("Apple")
          .hasNoChipName("Banana")
          .hasChipNames(["Apple", "Cherry pie"]);
        const results = captured(assert, () => {
          assert.dSelect(select).hasChip(2);
          assert.dSelect(select).hasNoChip(1);
          assert.dSelect(select).hasChipName("Fruit: Apple");
          assert.dSelect(select).hasChipName("App");
          assert.dSelect(select).hasNoChipName("Apple");
          assert.dSelect(select).hasChipNames(["Cherry pie", "Apple"]);
          assert
            .dSelect(select)
            .hasChipNames(["Fruit: Apple", "Fruit: Cherry pie"]);
        });
        assert.deepEqual(
          results.map((result) => result.result),
          Array(7).fill(false),
          "each wrong expectation fails"
        );
      });

      test("checks option names, descriptions and the empty message, chained", async function (assert) {
        const fruits = [
          { id: 1, name: "Apple", note: "Crisp" },
          { id: 2, name: "Beet" },
        ];
        await render(
          <template>
            <DSelect
              @descriptionField="note"
              @options={{fruits}}
              @texts={{hash noResults="Nothing grows here"}}
            >
              <:option as |option|>Fruit: {{option.label}}</:option>
            </DSelect>
          </template>
        );
        const select = dSelect();
        await select.open();

        assert
          .dSelect(select)
          .hasOptionNames(["Apple", "Beet"])
          .hasOptionLabels(["Fruit: Apple", "Fruit: Beet"])
          .hasOptionDescription(1, "Crisp")
          .hasNoOptionDescription(2)
          .hasNoMessage("empty");
        const listed = captured(assert, () => {
          assert
            .dSelect(select)
            .hasOptionNames(["Fruit: Apple", "Fruit: Beet"]);
          assert.dSelect(select).hasOptionDescription(1, "Juicy");
          assert.dSelect(select).hasOptionDescription(1, "Cri");
          assert.dSelect(select).hasOptionDescription(2, "Crisp");
          assert.dSelect(select).hasOptionDescription(3, "Crisp");
          assert.dSelect(select).hasNoOptionDescription(1);
          assert.dSelect(select).hasNoOptionDescription(3);
          assert.dSelect(select).hasMessage("empty", "Nothing grows here");
        });

        await select.search("zzz");
        assert.dSelect(select).hasMessage("empty", "Nothing grows here");
        const empty = captured(assert, () => {
          assert.dSelect(select).hasMessage("empty", "Nothing here");
          assert.dSelect(select).hasMessage("empty", "Nothing grows");
          assert.dSelect(select).hasNoMessage("empty");
        });

        assert.deepEqual(
          [...listed, ...empty].map((result) => result.result),
          Array(11).fill(false),
          "each wrong expectation fails"
        );
      });

      test("checks and reads each message the open list shows", async function (assert) {
        const many = () => ({ options: ITEMS, total: 30 });
        const failing = () => Promise.reject(new Error("load failed"));

        await render(
          <template>
            <div class="min-chars"><DSelect
                @minChars={{3}}
                @options={{ITEMS}}
                @texts={{hash minChars="Keep typing"}}
              /></div>
            <div class="limit"><DSelect
                @maximum={{2}}
                @multiple={{true}}
                @options={{ITEMS}}
                @texts={{hash maximum="Full"}}
                @value={{array 1 2}}
              /></div>
            <div class="type-hint"><DSelect
                @allowCreate={{true}}
                @createOption={{createTyped}}
                @options={{ITEMS}}
                @texts={{hash typeHint="Or add one"}}
              /></div>
            <div class="more-results"><DSelect
                @debounce={{false}}
                @load={{many}}
                @maxLoaded={{3}}
                @texts={{hash maxLoaded="Narrow it"}}
              /></div>
            <div class="error"><DSelect
                @debounce={{false}}
                @load={{failing}}
                @texts={{hash loadError="Broken"}}
              /></div>
          </template>
        );

        for (const [host, kind, text] of [
          ["min-chars", "minChars", "Keep typing"],
          ["limit", "limit", "Full"],
          ["type-hint", "typeHint", "Or add one"],
          ["more-results", "moreResults", "Narrow it"],
          ["error", "error", "Broken"],
        ]) {
          const select = dSelect(`.${host} .d-select`);
          await select.open();

          assert.strictEqual(select.message(kind), text, `${kind}: read`);
          assert.strictEqual(
            select.message("empty"),
            null,
            `${kind}: no other`
          );
          assert.dSelect(select).hasMessage(kind).hasMessage(kind, text);
          const results = captured(assert, () => {
            assert.dSelect(select).hasMessage(kind, "Something else");
            assert.dSelect(select).hasNoMessage(kind);
            assert.dSelect(select).hasMessage("empty");
          });
          assert.deepEqual(
            results.map((result) => result.result),
            [false, false, false],
            `${kind}: each wrong expectation fails`
          );

          await select.close();
          const closed = captured(assert, () =>
            assert.dSelect(select).hasNoMessage(kind)
          );
          assert.false(closed[0].result, `${kind}: a closed select fails`);
          assert.throws(
            () => select.message(kind),
            /closed/,
            `${kind}: a closed select can't be read`
          );
        }
        assert.throws(
          () => dSelect(".limit .d-select").message("nope"),
          /unknown message kind nope/
        );
      });

      test("checks and reads the caret", async function (assert) {
        await render(
          <template>
            <div class="turned"><DSelect
                @caretIcon="chevron-down"
                @options={{ITEMS}}
              /></div>
            <div class="bare"><DSelect
                @options={{ITEMS}}
                @showCaret={{false}}
              /></div>
          </template>
        );
        const turned = dSelect(".turned .d-select");
        const bare = dSelect(".bare .d-select");

        assert.dSelect(turned).hasCaret().hasCaret("chevron-down");
        assert.dSelect(bare).hasNoCaret();
        assert.dom(turned.caretElement()).hasClass("d-icon-chevron-down");
        assert.throws(() => bare.caretElement(), /caret/);

        const results = captured(assert, () => {
          assert.dSelect(turned).hasCaret("angle-down");
          assert.dSelect(turned).hasNoCaret();
          assert.dSelect(bare).hasCaret();
        });
        assert.deepEqual(
          results.map((result) => result.result),
          Array(3).fill(false),
          "each wrong expectation fails"
        );
      });

      test("checks and reads the trigger's icon", async function (assert) {
        const marked = [
          { id: 1, name: "Apple", icon: "bolt" },
          { id: 2, name: "Banana" },
        ];
        const held = [1];
        await render(
          <template>
            <div class="own"><DSelect @icon="star" @options={{ITEMS}} /></div>
            <div class="held"><DSelect
                @iconField="icon"
                @options={{marked}}
                @value={{1}}
              /></div>
            <div class="glyph"><DSelect @options={{ITEMS}} @value={{2}}>
                <:selection as |option|>
                  <span class="d-select__glyph">{{dIcon "check"}}</span>
                  {{~option.label~}}
                </:selection>
              </DSelect></div>
            <div class="plain"><DSelect @options={{ITEMS}} @value={{1}} /></div>
            <div class="chips"><DSelect
                @iconField="icon"
                @multiple={{true}}
                @options={{marked}}
                @value={{held}}
              /></div>
          </template>
        );
        const own = dSelect(".own .d-select");
        const plain = dSelect(".plain .d-select");

        assert.dSelect(own).hasIcon("star");
        assert.dSelect(".held .d-select").hasIcon("bolt", "the held option's");
        assert.dSelect(".glyph .d-select").hasIcon("check", "a block's glyph");
        assert.dSelect(plain).hasNoIcon();
        assert
          .dSelect(".chips .d-select")
          .hasNoIcon("a chip's icon is not the trigger's");
        assert.dom(own.iconElement()).hasClass("d-icon-star");
        assert
          .dom(dSelect(".glyph .d-select").iconElement())
          .hasClass("d-select__glyph");
        assert.throws(() => plain.iconElement(), /icon/);

        const results = captured(assert, () => {
          assert.dSelect(own).hasIcon("bolt");
          assert.dSelect(own).hasNoIcon();
          assert.dSelect(plain).hasIcon("star");
        });
        assert.deepEqual(
          results.map((result) => result.result),
          Array(3).fill(false),
          "each wrong expectation fails"
        );
      });

      test("checks and reads a row's icon and the held-row marker", async function (assert) {
        const marked = [
          { id: 1, name: "Apple", icon: "bolt" },
          { id: 2, name: "Banana" },
        ];
        await render(
          <template>
            <div class="rows"><DSelect
                @iconField="icon"
                @options={{marked}}
                @selectedIcon="star"
                @value={{2}}
              /></div>
            <div class="glyphs"><DSelect @options={{ITEMS}}>
                <:option as |option|>
                  <span class="d-select__glyph">{{dIcon "check"}}</span>
                  {{~option.label~}}
                </:option>
              </DSelect></div>
            <div class="boxes"><DSelect
                @multiple={{true}}
                @options={{ITEMS}}
              /></div>
          </template>
        );
        const rows = dSelect(".rows .d-select");
        const closed = captured(assert, () =>
          assert.dSelect(rows).hasOptionIcon(1, "bolt")
        );
        await rows.open();

        assert.dSelect(rows).hasOptionIcon(1, "bolt").hasNoOptionIcon(2);
        assert.strictEqual(rows.option(1).icon, "bolt");
        assert.strictEqual(rows.option(2).icon, null);
        assert.strictEqual(rows.option(2).selectedIcon, "star");
        assert.dom(rows.optionIconElement(1)).hasClass("d-icon-bolt");
        assert.throws(() => rows.optionIconElement(2), /icon/);
        const wrong = captured(assert, () => {
          assert.dSelect(rows).hasOptionIcon(1, "star");
          assert.dSelect(rows).hasOptionIcon(2, "bolt");
          assert.dSelect(rows).hasOptionIcon(9, "bolt");
          assert.dSelect(rows).hasNoOptionIcon(1);
          assert.dSelect(rows).hasNoOptionIcon(9);
        });
        await rows.close();

        const glyphs = dSelect(".glyphs .d-select");
        await glyphs.open();
        assert.dSelect(glyphs).hasOptionIcon(1, "check", "a block's glyph");
        assert.dom(glyphs.optionIconElement(1)).hasClass("d-select__glyph");
        await glyphs.close();

        const boxes = dSelect(".boxes .d-select");
        await boxes.open();
        assert.strictEqual(
          boxes.option(1).selectedIcon,
          null,
          "a checkbox marker is not an icon"
        );

        assert.deepEqual(
          [...closed, ...wrong].map((result) => result.result),
          Array(6).fill(false),
          "each wrong expectation fails"
        );
      });

      test("checks the caption and the hidden chip count", async function (assert) {
        const held = [1, 2, 3];
        await render(
          <template>
            <div class="captioned"><DSelect
                @options={{ITEMS}}
                @texts={{hash caption="Sort by"}}
              /></div>
            <div class="many"><DSelect
                @maxVisibleChips={{1}}
                @multiple={{true}}
                @options={{ITEMS}}
                @value={{held}}
              /></div>
          </template>
        );
        const captioned = dSelect(".captioned .d-select");
        const many = dSelect(".many .d-select");

        assert.dSelect(captioned).hasCaption("Sort by").hasNoMoreChips();
        assert.dSelect(many).hasMoreChips("+2").hasNoCaption();

        const results = captured(assert, () => {
          assert.dSelect(captioned).hasCaption("Order");
          assert.dSelect(captioned).hasNoCaption();
          assert.dSelect(captioned).hasMoreChips("+2");
          assert.dSelect(many).hasMoreChips("2");
          assert.dSelect(many).hasNoMoreChips();
        });
        assert.deepEqual(
          results.map((result) => result.result),
          Array(5).fill(false),
          "each wrong expectation fails"
        );
      });

      test("reads every listed row as an element, in order", async function (assert) {
        await render(
          <template>
            <div class="picked"><DSelect @options={{ITEMS}} /></div>
            <div class="list"><DSelectList @options={{ITEMS}} /></div>
          </template>
        );
        const select = dSelect(".picked .d-select");

        assert.throws(() => select.optionElements(), /closed/);
        await select.open();
        assert.deepEqual(
          select.optionElements().map((row) => row.dataset.value),
          ["1", "2", "3"],
          "only this select's rows"
        );
        assert.strictEqual(select.optionElements()[1], select.optionElement(2));
      });

      test("reads the create row as an element, whatever its value", async function (assert) {
        const createNew = (filter) => ({ id: `new:${filter}`, name: filter });
        await render(
          <template>
            <DSelect
              @allowCreate={{true}}
              @createOption={{createNew}}
              @options={{ITEMS}}
            />
          </template>
        );
        const select = dSelect();

        assert.throws(() => select.createOptionElement(), /closed/);
        await select.search("an");
        assert.strictEqual(
          select.createOptionElement(),
          select.optionElement("new:an"),
          "the row that creates the typed text, beside a match"
        );
        assert.strictEqual(select.optionElements().length, 2);
        await select.search("");
        assert.throws(
          () => select.createOptionElement(),
          /the create option was not found/
        );
      });

      test("checks and reads the footer and the list header", async function (assert) {
        await render(
          <template>
            <div class="framed"><DSelect @options={{ITEMS}}>
                <:listHeader>Suggested</:listHeader>
                <:footer><a href="/fruits">All fruits</a></:footer>
              </DSelect></div>
            <div class="bare"><DSelect @options={{ITEMS}} /></div>
          </template>
        );
        const framed = dSelect(".framed .d-select");
        const bare = dSelect(".bare .d-select");

        assert.throws(() => framed.footerElement(), /closed/);
        const closed = captured(assert, () => {
          assert.dSelect(framed).hasFooter();
          assert.dSelect(framed).hasNoListHeader();
        });

        await framed.open();
        assert.dSelect(framed).hasFooter().hasListHeader();
        assert.dom(framed.listHeaderElement()).hasText("Suggested");
        assert.dom("a", framed.footerElement()).hasAttribute("href", "/fruits");
        const shown = captured(assert, () => {
          assert.dSelect(framed).hasNoFooter();
          assert.dSelect(framed).hasNoListHeader();
        });
        await framed.close();

        await bare.open();
        assert.dSelect(bare).hasNoFooter().hasNoListHeader();
        assert.throws(() => bare.footerElement(), /footer/);
        assert.throws(() => bare.listHeaderElement(), /list header/);
        const missing = captured(assert, () => {
          assert.dSelect(bare).hasFooter();
          assert.dSelect(bare).hasListHeader();
        });

        assert.deepEqual(
          [...closed, ...shown, ...missing].map((result) => result.result),
          Array(6).fill(false),
          "each wrong expectation fails"
        );
      });

      test("checks and waits for the loading list", async function (assert) {
        let release;
        const answer = new Promise((resolve) => (release = resolve));
        const slow = () => answer;
        await render(
          <template><DSelect @debounce={{false}} @load={{slow}} /></template>
        );
        const select = dSelect();

        const waiting = select.waitForLoadingList();
        const opening = select.open();
        await waiting;
        assert.dSelect(select).hasLoadingList();
        const loading = captured(assert, () => {
          assert.dSelect(select).hasNoLoadingList();
        });

        release(ITEMS);
        await opening;
        assert.dSelect(select).hasNoLoadingList();
        const loaded = captured(assert, () => {
          assert.dSelect(select).hasLoadingList();
        });

        await select.close();
        const closed = captured(assert, () => {
          assert.dSelect(select).hasLoadingList();
          assert.dSelect(select).hasNoLoadingList();
        });

        assert.deepEqual(
          [...loading, ...loaded, ...closed].map((result) => result.result),
          Array(4).fill(false),
          "each wrong expectation fails"
        );
      });

      test("rows paging in below the loaded ones are not the loading list", async function (assert) {
        enableVirtualization();
        let release;
        const rest = new Promise((resolve) => (release = resolve));
        const rows = (from) =>
          Array.from({ length: 50 }, (_, index) => ({
            id: from + index,
            name: `Row ${from + index}`,
          }));
        const load = async (_filter, { page }) => {
          if (page > 1) {
            await rest;
            return { options: rows(51), total: 100 };
          }
          return { options: rows(1), total: 100 };
        };
        await render(
          <template><DSelect @debounce={{false}} @load={{load}} /></template>
        );
        const select = dSelect();
        await select.open();

        try {
          const viewport = find(".d-select__content .d-virtual-list");
          viewport.scrollTop = viewport.scrollHeight;
          await waitUntil(() =>
            find("[role='listbox']:not(.--loading) .d-select__skeleton")
          );
          assert.dSelect(select).hasNoLoadingList();
        } finally {
          release();
          await settled();
        }
      });

      test("checks and waits for a pending update", async function (assert) {
        let release;
        const answer = new Promise((resolve) => (release = resolve));
        const later = (_record, control) =>
          control.update(async (scope) => {
            await answer;
            scope.select(ITEMS[1]);
          });
        const options = [
          selectOption({ id: "later", name: "Later" }, { onSelect: later }),
          ...ITEMS,
        ];
        await render(
          <template>
            <div class="single"><DSelect @options={{options}} /></div>
            <div class="list"><DSelectList @options={{ITEMS}} /></div>
          </template>
        );
        const select = dSelect(".single .d-select");

        assert.dSelect(select).hasNoPendingUpdate();
        const idle = captured(assert, () => {
          assert.dSelect(select).hasPendingUpdate();
        });

        const picking = select.select("later");
        await select.waitForPendingUpdate();
        assert.dSelect(select).hasPendingUpdate();
        const pending = captured(assert, () => {
          assert.dSelect(select).hasNoPendingUpdate();
        });

        release();
        await picking;
        await settled();
        assert.dSelect(select).hasNoPendingUpdate();

        const list = dSelect(".list .d-select");
        assert.throws(() => assert.dSelect(list).hasNoPendingUpdate(), /list/);

        assert.deepEqual(
          [...idle, ...pending].map((result) => result.result),
          Array(2).fill(false),
          "each wrong expectation fails"
        );
      });

      test("reads the label, a row's description and the panel as elements", async function (assert) {
        const described = [
          { id: 1, name: "Apple", description: "Crisp" },
          { id: 2, name: "Beet" },
        ];
        await render(
          <template>
            <div class="held"><DSelect
                @descriptionField="description"
                @options={{described}}
                @value={{1}}
                @variant="button"
              /></div>
            <div class="empty"><DSelect
                @options={{ITEMS}}
                @texts={{hash placeholder="Pick one"}}
                @variant="button"
              /></div>
            <div class="typed"><DSelect @options={{ITEMS}} @value={{1}} /></div>
            <div class="many"><DSelect
                @multiple={{true}}
                @options={{ITEMS}}
              /></div>
            <div class="list"><DSelectList @options={{ITEMS}} /></div>
          </template>
        );
        const held = dSelect(".held .d-select");

        assert.dom(held.labelElement()).hasText("Apple");
        assert
          .dom(dSelect(".empty .d-select").labelElement())
          .hasText("Pick one");
        assert
          .dom(dSelect(".typed .d-select").labelElement())
          .hasValue("Apple", "a typeahead shows its label in its input");
        assert.throws(() => dSelect(".many .d-select").labelElement(), /chips/);

        assert.throws(() => held.panelElement(), /closed/);
        assert.throws(() => held.optionDescriptionElement(1), /closed/);
        await held.open();
        assert.dom(held.optionDescriptionElement(1)).hasText("Crisp");
        assert.throws(() => held.optionDescriptionElement(2), /description/);
        assert.true(
          held.panelElement().contains(held.optionElement(1)),
          "the panel holds the rows"
        );
        assert.false(
          held.root().contains(held.panelElement()),
          "and is not the trigger"
        );

        const list = dSelect(".list .d-select");
        assert.strictEqual(
          list.panelElement(),
          list.root(),
          "a list is its own panel"
        );
      });

      test("checks and reads group headers and dividers", async function (assert) {
        const groupHeader = (key) => `Section ${key}`;
        const divided = [
          { id: 1, name: "Apple" },
          selectOption({ id: 2, name: "Beet" }, { divider: "before" }),
          { id: 3, name: "Cherry pie" },
          selectOption({ id: 4, name: "Date" }, { divider: "after" }),
          { id: 5, name: "Elderberry" },
        ];

        await render(
          <template>
            <div class="divided"><DSelect @options={{divided}} /></div>
            <div class="grouped"><DSelect
                @groupBy="section"
                @groupHeader={{groupHeader}}
                @options={{SECTIONED}}
              /></div>
            <div class="shelved"><DSelect
                @groupBy="section"
                @groupHeader={{groupHeader}}
                @options={{SECTIONED}}
              >
                <:groupHeader as |header|>Shelf: {{header.label}}</:groupHeader>
              </DSelect></div>
          </template>
        );

        const list = dSelect(".divided .d-select");
        await list.open();
        assert
          .dSelect(list)
          .hasDividerBefore(2)
          .hasDividerAfter(1)
          .hasDividerAfter(4)
          .hasDividerBefore(5)
          .hasNoDividerBefore(1)
          .hasNoDividerBefore(3)
          .hasNoDividerAfter(2)
          .hasNoDividerAfter(5)
          .hasDividersBefore([2, 5])
          .hasNoGroupHeaders();
        assert.deepEqual(list.groupHeaders(), [], "a list with no groups");
        const divider = captured(assert, () => {
          assert.dSelect(list).hasDividerBefore(3);
          assert.dSelect(list).hasDividerAfter(5);
          assert.dSelect(list).hasNoDividerBefore(2);
          assert.dSelect(list).hasNoDividerAfter(4);
          assert.dSelect(list).hasDividerBefore(9);
          assert.dSelect(list).hasNoDividerAfter(9);
          assert.dSelect(list).hasDividersBefore([2]);
          assert.dSelect(list).hasDividersBefore([2, 4]);
          assert.dSelect(list).hasNoDividers();
          assert.dSelect(list).hasGroupHeaders(["Section fruit"]);
        });
        await list.close();

        const grouped = dSelect(".grouped .d-select");
        await grouped.open();
        assert.deepEqual(grouped.groupHeaders(), [
          "Section fruit",
          "Section root",
        ]);
        assert
          .dSelect(grouped)
          .hasGroupHeaders(["Section fruit", "Section root"])
          .hasNoDividers();
        const header = captured(assert, () => {
          assert.dSelect(grouped).hasNoGroupHeaders();
          assert
            .dSelect(grouped)
            .hasGroupHeaders(["Section root", "Section fruit"]);
        });
        await grouped.close();

        const shelved = dSelect(".shelved .d-select");
        await shelved.open();
        assert.deepEqual(
          shelved.groupHeaders(),
          ["Shelf: Section fruit", "Shelf: Section root"],
          "a header block's text, not the hidden label"
        );
        await shelved.close();

        const closed = captured(assert, () => {
          assert.dSelect(shelved).hasNoGroupHeaders();
          assert.dSelect(shelved).hasNoDividers();
          assert.dSelect(shelved).hasNoDividerBefore(1);
        });
        assert.throws(() => shelved.groupHeaders(), /closed/);

        assert.deepEqual(
          [...divider, ...header, ...closed].map((result) => result.result),
          Array(15).fill(false),
          "each wrong expectation fails"
        );
      });

      test("waitForMessage waits for a message that shows while a load is pending", async function (assert) {
        let release;
        const answer = new Promise((resolve) => (release = resolve));
        const slow = () => answer;

        await render(
          <template>
            <DSelect
              @debounce={{false}}
              @load={{slow}}
              @loadingStatus={{true}}
              @texts={{hash loadingLabel="Fetching"}}
            />
          </template>
        );
        const select = dSelect();
        const waiting = select.waitForMessage("loading");
        await new Promise((resolve) => setTimeout(resolve, 20));
        assert
          .dSelect(select)
          .isClosed("the wait starts before the list opens");
        const opening = select.open();

        await waiting;
        assert.dSelect(select).hasMessage("loading", "Fetching");

        release(ITEMS);
        await opening;
        assert.dSelect(select).hasNoMessage("loading");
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
          <div class="button"><DSelect
              @options={{ITEMS}}
              @value={{2}}
              @variant="button"
            >
              <:selection>Chosen fruit</:selection>
            </DSelect></div>
          <div class="typeahead"><DSelect @options={{ITEMS}} @value={{3}}>
              <:selection>Picked fruit</:selection>
            </DSelect></div>
        </template>
      );
      assert
        .dSelect(".button .d-select")
        .hasName("Banana")
        .hasLabel("Chosen fruit");
      assert
        .dSelect(".typeahead .d-select")
        .hasLabel("Picked fruit", "a typeahead shows it beside its input");
    });
  }
);
/** A create record whose id and name are the typed text. */
const createTyped = (filter) => ({ id: filter, name: filter });
