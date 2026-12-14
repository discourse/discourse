import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { getDebugFunction, setDebugFunction } from "@ember/debug";
import { trackedObject } from "@ember/reactive/collections";
import {
  click,
  fillIn,
  find,
  findAll,
  focus,
  render,
  rerender,
  settled,
  setupOnerror,
  triggerKeyEvent,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import A11yLiveRegions from "discourse/components/a11y/live-regions";
import { forceMobile } from "discourse/lib/mobile";
import { disableClearA11yAnnouncementsInTests } from "discourse/services/a11y";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import DSelect from "discourse/ui-kit/select/d-select";
import DSelectList from "discourse/ui-kit/select/d-select-list";
import { selectOption } from "discourse/ui-kit/select/select-engine";

const INITIAL_ITEMS = [
  { id: 1, name: "Apple" },
  { id: 2, name: "Banana" },
  { id: 3, name: "Cherry" },
];
const EMPTY_ITEMS = [];

/** Records with two fields for each thing a field argument can name. */
const RICH_ITEMS = [
  {
    id: 1,
    name: "Apple",
    title: "Manzana",
    icon: "star",
    badge: "heart",
    note: "Red",
    detail: "Round",
    color: "warm",
    size: "small",
  },
  {
    id: 2,
    name: "Banana",
    title: "Platano",
    icon: "star",
    badge: "heart",
    note: "Yellow",
    detail: "Long",
    color: "warm",
    size: "big",
  },
  {
    id: 3,
    name: "Kiwi",
    title: "Quivi",
    icon: "star",
    badge: "heart",
    note: "Green",
    detail: "Oval",
    color: "cold",
    size: "big",
  },
];

/** An argument, two values for it, and what else the select needs to show them. */
const FOLLOWED_ARGS = [
  ["labelField", "name", "title"],
  ["iconField", "icon", "badge"],
  ["descriptionField", "note", "detail"],
  ["filterBy", "name", "title", { query: "an" }],
  ["groupBy", "color", "size", { groupHeader: (key) => `Group ${key}` }],
  ["groupDividers", true, false, { groupBy: "color" }],
  [
    "groupHeader",
    (key) => `Old ${key}`,
    (key) => `New ${key}`,
    { groupBy: "color" },
  ],
  [
    "groupFooter",
    (key) => `Old ${key}`,
    (key) => `New ${key}`,
    { groupBy: "color" },
  ],
  [
    "extraOptions",
    () => [{ id: 8, name: "Old extra" }],
    () => [{ id: 9, name: "New extra" }],
  ],
  [
    "createOption",
    undefined,
    (filter) => ({ id: filter, name: filter }),
    { allowCreate: true, query: "Pear" },
  ],
];

/** What the error calls an argument, its name, and two values for it. */
const BUILT_AROUND_ARGS = [
  ["`@kind`", "kind", "probe", "other"],
  ["`@identifier`", "identifier", "one", "two"],
  ["`@variant`", "variant", "button", "static"],
  ["`@valueField`", "valueField", undefined, "name"],
  ["`@normalizeKey`", "normalizeKey", undefined, (key) => key.toLowerCase()],
  ["Whether `@load` is given", "load", undefined, () => INITIAL_ITEMS],
  ["Whether `@load` is given", "load", () => INITIAL_ITEMS, undefined],
  ["The keys of `@kindConfig`", "kindConfig", { a: 1 }, { a: 1, b: 2 }],
  [
    "The recipe's own keys in `@kindTexts`",
    "kindTexts",
    { prompt: "Pick" },
    { prompt: "Pick", hint: "Or not" },
  ],
  [
    "The keys of `@kindTextWrappers`",
    "kindTextWrappers",
    undefined,
    { emptyMessage: (text) => text },
  ],
];

function testState() {
  return trackedObject({
    items: INITIAL_ITEMS,
    valueRecords: undefined,
    valueItemsMulti: undefined,
    value: 1,
    multiple: false,
    minChars: undefined,
    allowCreate: false,
    labelField: "title",
  });
}

function optionLabels() {
  return findAll("[role='option']").map((option) => option.textContent.trim());
}

/** What the open list shows: whether it has a search, then each part, cursor aside. */
function listed() {
  return [
    document.querySelectorAll(".d-select__filter").length,
    ...findAll("[role='listbox'] *")
      .filter((element) => element.matches("[class*='d-select__'], svg"))
      .map((element) =>
        [
          element.getAttribute("role"),
          element.getAttribute("class").replace(" --active", ""),
          element.textContent.trim(),
        ].join("|")
      ),
  ];
}

module(
  "Integration | ui-kit | select | DSelect | reactivity",
  function (hooks) {
    setupRenderingTest(hooks);

    test("a plain reactive @options array updates an open client list", async function (assert) {
      const state = testState();

      await render(
        <template>
          <DSelect @options={{state.items}} @variant="button" />
        </template>
      );
      await click(".d-select__trigger");

      assert.deepEqual(
        optionLabels(),
        ["Apple", "Banana", "Cherry"],
        "the initial plain array supplies the options"
      );

      state.items = [
        { id: 1, name: "Apricot" },
        { id: 4, name: "Dragonfruit" },
      ];
      await settled();

      assert.deepEqual(
        optionLabels(),
        ["Apricot", "Dragonfruit"],
        "replacing the plain array removes, renames, and adds rendered options"
      );
    });

    test("changing @options restarts a debounced list, also after each debounced re-filter", async function (assert) {
      const state = testState();

      await render(
        <template>
          <DSelect
            @debounce={{true}}
            @options={{state.items}}
            @variant="button"
          />
        </template>
      );
      await click(".d-select__trigger");

      assert.deepEqual(
        optionLabels(),
        ["Apple", "Banana", "Cherry"],
        "the debounced path resolves the initial list"
      );

      state.items = [{ id: 5, name: "Elderberry" }];
      await settled();

      assert.deepEqual(
        optionLabels(),
        ["Elderberry"],
        "a new effective item source invalidates the async list context"
      );

      // A re-filter runs the source from the debounce timer, outside autotracking, so only
      // loadContext's own dependency on the effective items can restart the list afterwards.
      const refiltered = testState();
      await render(
        <template>
          <DSelect
            @debounce={{true}}
            @options={{refiltered.items}}
            @variant="button"
          />
        </template>
      );
      await click(".d-select__trigger");
      await fillIn(".d-select__filter", "e");

      assert.deepEqual(
        optionLabels(),
        ["Apple", "Cherry"],
        "the debounced re-filter resolves"
      );

      refiltered.items = [{ id: 5, name: "Elderberry" }];
      await settled();
      assert.deepEqual(
        optionLabels(),
        ["Elderberry"],
        "the first replacement restarts the list"
      );

      await fillIn(".d-select__filter", "el");
      refiltered.items = [{ id: 6, name: "Fennel" }];
      await settled();
      assert.deepEqual(
        optionLabels(),
        ["Fennel"],
        "a replacement after another re-filter also restarts the list"
      );
    });

    test("late @valueRecords data refreshes every desktop selection surface", async function (assert) {
      const state = testState();
      state.value = 2;

      await render(
        <template>
          <DSelect
            class="late-default"
            @options={{EMPTY_ITEMS}}
            @value={{state.value}}
            @valueRecords={{state.valueRecords}}
          />
          <DSelect
            class="late-custom"
            @options={{EMPTY_ITEMS}}
            @value={{state.value}}
            @valueRecords={{state.valueRecords}}
          >
            <:selection as |option|>
              {{~option.record.name~}}
            </:selection>
          </DSelect>
          <DSelect
            class="late-button"
            @options={{EMPTY_ITEMS}}
            @value={{state.value}}
            @valueRecords={{state.valueRecords}}
            @variant="button"
          />
          <DSelect
            class="late-multi"
            @multiple={{true}}
            @options={{EMPTY_ITEMS}}
            @value={{state.value}}
            @valueRecords={{state.valueItemsMulti}}
          />
        </template>
      );

      assert
        .dom(".late-default [role='combobox']")
        .hasValue("Unknown item (2)", "the default trigger starts unresolved");
      assert
        .dom(".late-custom .d-select__presentation")
        .hasText("Unknown item (2)", "an unresolved value bypasses :selection");
      assert
        .dom(".late-button .d-select__value")
        .hasText("Unknown item (2)", "the control selection starts unresolved");
      assert
        .dom(".late-multi .d-select__chip-label")
        .hasText("Unknown item (2)", "the chip starts unresolved");

      state.valueRecords = { id: 2, name: "Banana" };
      state.valueItemsMulti = [{ id: 2, name: "Banana" }];
      await settled();

      assert
        .dom(".late-default [role='combobox']")
        .hasValue("Banana", "the default typeahead label resolves late");
      assert
        .dom(".late-custom .d-select__presentation")
        .hasText("Banana", "the yielded typeahead selection resolves late");
      assert
        .dom(".late-button .d-select__value")
        .hasText("Banana", "the control selection resolves late");
      assert
        .dom(".late-multi .d-select__chip-label")
        .hasText("Banana", "the chip resolves late");
    });

    test("late @valueRecords data refreshes the mobile selection surface", async function (assert) {
      forceMobile();
      const state = testState();
      state.value = 2;

      await render(
        <template>
          <DSelect
            @options={{EMPTY_ITEMS}}
            @value={{state.value}}
            @valueRecords={{state.valueRecords}}
          />
        </template>
      );

      assert
        .dom(".d-select__presentation")
        .hasText("Unknown item (2)", "the mobile trigger starts unresolved");

      state.valueRecords = { id: 2, name: "Banana" };
      await settled();

      assert
        .dom(".d-select__presentation")
        .hasText(
          "Banana",
          "the mobile trigger resolves late valueRecords data"
        );
    });

    test("@multiple changes selection shape and the default close behavior", async function (assert) {
      const state = testState();
      const onChange = (value) => {
        state.value = value;
      };

      await render(
        <template>
          <DSelect
            @multiple={{state.multiple}}
            @onChange={{onChange}}
            @options={{state.items}}
            @value={{state.value}}
          />
        </template>
      );

      await fillIn("[role='combobox']", "ban");
      await click("[role='option']");

      assert.strictEqual(state.value, 2, "single selection replaces the value");
      assert.dom("[role='listbox']").doesNotExist("single selection closes");

      state.value = [2];
      state.multiple = true;
      await settled();

      assert
        .dom(".d-select__chip-label")
        .hasText(
          "Banana",
          "the reshaped value renders as a chip after the flip"
        );

      await fillIn(".d-select__trigger [role='combobox']", "cher");
      await click("[role='option']");

      assert.deepEqual(
        state.value,
        [2, 3],
        "multi selection appends to the current value"
      );
      assert
        .dom(".d-select__chip")
        .exists({ count: 2 }, "both selected values render as chips");
      assert.dom("[role='listbox']").exists("multi selection stays open");
    });

    test("raising @minChars closes the list gate for the current query", async function (assert) {
      const state = testState();

      await render(
        <template>
          <DSelect @minChars={{state.minChars}} @options={{state.items}} />
        </template>
      );
      await fillIn("[role='combobox']", "ap");

      assert
        .dom("[role='option']")
        .exists({ count: 1 }, "the initial minimum permits the query")
        .hasText("Apple", "the matching option is visible");

      state.minChars = 3;
      await settled();

      assert
        .dom(".d-select__min-chars")
        .hasText(
          "Keep typing 1 more character…",
          "the current short query is gated by the new minimum"
        );
      assert
        .dom("[role='listbox']")
        .doesNotExist("the options disappear below the new minimum");
    });

    test("@allowCreate toggles the create row for the current filter", async function (assert) {
      const state = testState();
      const createOption = (filter) => ({
        id: filter,
        name: filter,
      });

      await render(
        <template>
          <DSelect
            @allowCreate={{state.allowCreate}}
            @createOption={{createOption}}
            @options={{state.items}}
          />
        </template>
      );
      await fillIn("[role='combobox']", "dragonfruit");

      assert
        .dom("[role='option'].--create")
        .doesNotExist("creation is initially disabled");

      state.allowCreate = true;
      await settled();

      assert
        .dom("[role='option'].--create")
        .hasText(
          "Add “dragonfruit”",
          "enabling creation adds the current proposal"
        );

      state.allowCreate = false;
      await settled();

      assert
        .dom("[role='option'].--create")
        .doesNotExist("disabling creation removes the proposal again");
    });

    test("providing both @options and @load warns and lists the loaded rows", async function (assert) {
      const warnStub = sinon.stub(console, "warn");
      const items = [{ id: "local", name: "Local result" }];
      const load = () => [{ id: "remote", name: "Remote result" }];

      await render(
        <template>
          <DSelect
            @debounce={{false}}
            @load={{load}}
            @options={{items}}
            @variant="button"
          />
        </template>
      );
      await click(".d-select__trigger");

      assert.true(
        warnStub.calledWithMatch(
          /`@options` and `@load` are mutually exclusive/
        ),
        "the warning names the conflicting sources"
      );
      assert
        .dom("[role='option']")
        .exists({ count: 1 })
        .hasText("Remote result", "@load wins");
    });

    for (const [key, before, after, { query, ...rest } = {}] of FOLLOWED_ARGS) {
      for (const open of [false, true]) {
        test(`a changed @${key} reaches a select that is ${open ? "open" : "closed"}`, async function (assert) {
          const state = trackedObject({ options: RICH_ITEMS, ...rest });
          state[key] = before;
          const renders = tracked([1]);
          const list = async () => {
            if (!find("[role='listbox']")) {
              await dSelect().open();
            }
            if (query) {
              await fillIn(".d-select__filter, input[role='combobox']", query);
            }
            return listed();
          };
          // A new id in `renders` draws a new select from the current arguments.
          await render(
            <template>
              {{#each renders.value as |id|}}
                <div data-render={{id}}>
                  <DSelect
                    @allowCreate={{state.allowCreate}}
                    @createOption={{state.createOption}}
                    @descriptionField={{state.descriptionField}}
                    @extraOptions={{state.extraOptions}}
                    @filterBy={{state.filterBy}}
                    @groupBy={{state.groupBy}}
                    @groupDividers={{state.groupDividers}}
                    @groupFooter={{state.groupFooter}}
                    @groupHeader={{state.groupHeader}}
                    @iconField={{state.iconField}}
                    @labelField={{state.labelField}}
                    @options={{state.options}}
                    @value={{1}}
                    @variant={{state.variant}}
                  />
                </div>
              {{/each}}
            </template>
          );
          const first = await list();
          if (!open) {
            await dSelect().close();
          }

          state[key] = after;
          await settled();
          const changed = await list();
          renders.value = [2];
          await settled();

          assert.deepEqual(
            changed,
            await list(),
            "it lists what a new select would"
          );
          assert.notDeepEqual(changed, first, "which is not what it listed");
        });
      }
    }

    test("a changed @load answers the next search, and a changed @resolveValues the next unknown value", async function (assert) {
      const loader = (source) => async (filter) => [
        { id: `${source}-1`, name: `${source} ${filter}` },
      ];
      const resolver = (source) => async (ids) =>
        ids.map((id) => ({ id, name: `${source} held ${id}` }));
      const state = trackedObject({
        load: loader("old"),
        resolveValues: resolver("old"),
        value: 1,
      });

      await render(
        <template>
          <DSelect
            @load={{state.load}}
            @resolveValues={{state.resolveValues}}
            @value={{state.value}}
            @variant="button"
          />
        </template>
      );
      assert.dom(".d-select__trigger").includesText("old held 1");
      await dSelect().open();

      state.load = loader("new");
      state.resolveValues = resolver("new");
      await fillIn(".d-select__filter", "pear");
      assert.deepEqual(optionLabels(), ["new pear"], "the new loader answers");

      state.value = 2;
      await settled();
      assert
        .dom(".d-select__trigger")
        .includesText("new held 2", "the new resolver answers");
    });

    for (const [name, key, before, after] of BUILT_AROUND_ARGS) {
      test(`changing ${name} fails, as the select is built around it`, async function (assert) {
        const errors = [];
        setupOnerror((error) => errors.push(error.message));
        const state = trackedObject({ kind: "probe", options: INITIAL_ITEMS });
        state[key] = before;

        await render(
          <template>
            <DSelect
              @identifier={{state.identifier}}
              @kind={{state.kind}}
              @kindConfig={{state.kindConfig}}
              @kindTexts={{state.kindTexts}}
              @kindTextWrappers={{state.kindTextWrappers}}
              @load={{state.load}}
              @normalizeKey={{state.normalizeKey}}
              @options={{unless state.load state.options}}
              @valueField={{state.valueField}}
              @variant={{state.variant}}
            />
          </template>
        );
        assert.deepEqual(errors, [], "nothing fails at first");

        state[key] = after;
        try {
          await settled();
        } catch (error) {
          errors.push(error.message);
        }
        assert.true(
          errors.some((message) =>
            message.includes(`${name} can't change once the select is created`)
          ),
          `it names the argument: ${errors.join()}`
        );
      });
    }

    test("in production, a changed @variant leaves the select as it was and usable by keyboard", async function (assert) {
      const state = trackedObject({ variant: "button", value: null });
      const onChange = (value) => (state.value = value);
      await render(
        <template>
          <DSelect
            @onChange={{onChange}}
            @options={{INITIAL_ITEMS}}
            @value={{state.value}}
            @variant={{state.variant}}
          />
        </template>
      );
      // Production builds have no assertions.
      const original = getDebugFunction("assert");
      setDebugFunction("assert", () => {});
      try {
        state.variant = "static";
        await settled();
        await dSelect().open();
        await triggerKeyEvent(document.activeElement, "keydown", "ArrowDown");
        await triggerKeyEvent(document.activeElement, "keydown", "Enter");
      } finally {
        setDebugFunction("assert", original);
      }
      assert.strictEqual(state.value, INITIAL_ITEMS[0].id);
    });

    test("an equal value for an argument the select is built around is no change", async function (assert) {
      const state = trackedObject({
        kindConfig: { tone: "warm", size: "big" },
        load: () => INITIAL_ITEMS,
        valueField: undefined,
      });

      await render(
        <template>
          <DSelect
            @kind="probe"
            @kindConfig={{state.kindConfig}}
            @load={{state.load}}
            @valueField={{state.valueField}}
          />
        </template>
      );
      state.kindConfig = { size: "small", tone: "cold" };
      state.load = () => [INITIAL_ITEMS[0]];
      state.valueField = "id";
      await settled();
      await dSelect().open();

      assert.deepEqual(optionLabels(), ["Apple"], "the select keeps working");
    });
  }
);

/** A promise whose settlement the test controls. */
function deferred() {
  let resolve;
  const promise = new Promise((done) => (resolve = done));
  return { promise, resolve };
}

/** Rows named after the category a loader was asked about. */
function rowsFor(context) {
  const id = context?.categoryId;
  return [
    { id: `${id}-a`, name: `Cat ${id} A` },
    { id: `${id}-b`, name: `Cat ${id} B` },
  ];
}

function contextState() {
  return trackedObject({
    categoryId: 1,
    tick: 0,
  });
}

/** Renders a button select whose load context follows `state.categoryId`, and opens it. */
async function openWithContext(state, load) {
  await render(
    <template>
      <DSelect
        @load={{load}}
        @loadContext={{hash categoryId=state.categoryId}}
        @variant="button"
      />
    </template>
  );
  await dSelect().open();
}

module(
  "Integration | ui-kit | select | DSelect | @loadContext",
  function (hooks) {
    setupRenderingTest(hooks);

    test("the loader receives the load context, and a change while closed re-queries on the next open", async function (assert) {
      const state = contextState();
      const load = sinon.spy((filter, opts) => rowsFor(opts.context));

      await openWithContext(state, load);
      assert.strictEqual(
        load.lastCall.args[1].context.categoryId,
        1,
        "opts.context carries the caller's values"
      );
      assert.deepEqual(
        optionLabels(),
        ["Cat 1 A", "Cat 1 B"],
        "the rows come from that context"
      );
      await dSelect().close();

      state.categoryId = 2;
      await settled();
      await dSelect().open();

      assert.deepEqual(
        optionLabels(),
        ["Cat 2 A", "Cat 2 B"],
        "reopening shows the new context's rows, not the settled ones"
      );
      assert.strictEqual(
        load.lastCall.args[1].context.categoryId,
        2,
        "the new query was asked with the new context"
      );
    });

    test("an equal context with a new identity reuses the settled list", async function (assert) {
      const state = contextState();
      const load = sinon.spy((filter, opts) => rowsFor(opts.context));

      class EqualContextHost extends Component {
        get loadContext() {
          // A fresh object on every tick, with the same values.
          const { categoryId, tick } = state;
          return { categoryId, counted: tick >= 0 };
        }

        <template>
          <DSelect
            @load={{load}}
            @loadContext={{this.loadContext}}
            @variant="button"
          />
        </template>
      }

      await render(<template><EqualContextHost /></template>);
      await dSelect().open();
      await dSelect().close();
      const calls = load.callCount;

      state.tick++;
      await settled();
      await dSelect().open();

      assert.strictEqual(
        load.callCount,
        calls,
        "values compared key by key: no new query"
      );
      assert.deepEqual(optionLabels(), ["Cat 1 A", "Cat 1 B"]);
    });

    test("a context change while open re-queries the open list", async function (assert) {
      const state = contextState();
      const load = sinon.spy((filter, opts) => rowsFor(opts.context));

      await openWithContext(state, load);
      await fillIn(".d-select__filter", "cat");

      state.categoryId = 3;
      await settled();

      assert.dom(".d-select__panel").exists("the panel stays open");
      assert.deepEqual(
        optionLabels(),
        ["Cat 3 A", "Cat 3 B"],
        "the open list shows the new context's rows"
      );
      assert.strictEqual(
        load.lastCall.args[0],
        "cat",
        "the re-query keeps the current filter"
      );
      assert.strictEqual(load.lastCall.args[1].context.categoryId, 3);
      assert.strictEqual(
        load.lastCall.args[1].offset,
        0,
        "the re-query starts from the first page"
      );
    });

    test("a pick that closes the panel defers its context change to the next open", async function (assert) {
      const picked = tracked(null);
      const load = sinon.spy((filter, opts) =>
        rowsFor({ categoryId: opts.context.picked ?? 1 })
      );
      const onChange = (value) => (picked.value = value);

      await render(
        <template>
          <DSelect
            @load={{load}}
            @loadContext={{hash picked=picked.value}}
            @onChange={{onChange}}
            @value={{null}}
          />
        </template>
      );
      await dSelect().search("cat");
      const calls = load.callCount;
      await dSelect().select("1-a");

      assert.dom(".d-select__panel").doesNotExist("the pick closes the panel");
      assert.strictEqual(
        load.callCount,
        calls,
        "the closing pick does not query again"
      );

      await dSelect().open();

      assert.strictEqual(
        load.lastCall.args[1].context.picked,
        "1-a",
        "the next open queries with the new context"
      );
    });

    test("a pick that keeps the panel open re-queries with the new context", async function (assert) {
      const picked = tracked([]);
      const load = sinon.spy((filter, opts) =>
        rowsFor({ categoryId: opts.context.picked.length + 1 })
      );
      const onChange = (value) => (picked.value = value);

      await render(
        <template>
          <DSelect
            @load={{load}}
            @loadContext={{hash picked=picked.value}}
            @multiple={{true}}
            @onChange={{onChange}}
            @value={{picked.value}}
          />
        </template>
      );
      await dSelect().open();
      await dSelect().select("1-a");

      assert.dom(".d-select__panel").exists("the panel stays open");
      assert.deepEqual(
        load.lastCall.args[1].context.picked,
        ["1-a"],
        "the open list was asked again with the new context"
      );
      assert.true(
        optionLabels().includes("Cat 2 A"),
        "the open list shows the new context's rows"
      );
    });

    test("a context reload does not retry an unavailable chip", async function (assert) {
      const state = contextState();
      const load = (filter, opts) => rowsFor(opts.context);
      const resolveValues = sinon.spy(() => []);

      await render(
        <template>
          <DSelect
            @load={{load}}
            @loadContext={{hash categoryId=state.categoryId}}
            @multiple={{true}}
            @resolveValues={{resolveValues}}
            @value={{array 99}}
            @variant="button"
          />
        </template>
      );
      await dSelect().open();
      const resolutions = resolveValues.callCount;

      state.categoryId = 2;
      await settled();

      assert.deepEqual(optionLabels(), ["Cat 2 A", "Cat 2 B"]);
      assert.strictEqual(
        resolveValues.callCount,
        resolutions,
        "unlike reload(), a context reload keeps held-value resolution as it was"
      );
    });

    test("a context change does not supersede an in-flight update", async function (assert) {
      const state = contextState();
      const gate = deferred();
      const onChange = sinon.spy();
      const contexts = [];
      const load = (filter, opts) => {
        contexts.push(opts.context?.categoryId);
        return rowsFor(opts.context);
      };
      const extraOptions = () => [
        selectOption(
          { id: "act", name: "Act later" },
          {
            onSelect(_record, control) {
              control.update(async (scope) => {
                await gate.promise;
                scope.select({ id: "late", name: "Late" });
              });
            },
          }
        ),
      ];

      await render(
        <template>
          <DSelect
            @extraOptions={{extraOptions}}
            @load={{load}}
            @loadContext={{hash categoryId=state.categoryId}}
            @multiple={{true}}
            @onChange={{onChange}}
            @variant="button"
          />
        </template>
      );
      await dSelect().open();
      // Clicked synchronously, so the update starts before the context changes.
      findAll("[role='option']")
        .find((row) => row.textContent.includes("Act later"))
        .click();
      try {
        state.categoryId = 2;
        await waitUntil(() => contexts.includes(2), {
          timeout: 3000,
          timeoutMessage: "the context change never re-queried",
        });
      } finally {
        gate.resolve();
        await settled();
      }

      assert.true(onChange.calledOnce, "the pending update still emits");
      assert.deepEqual(
        onChange.lastCall?.args[0],
        ["late"],
        "with the value it chose"
      );
    });

    for (const minChars of [undefined, 2]) {
      test(`a context change drops a paste still being resolved${minChars ? ", also before the first search" : ""}`, async function (assert) {
        const state = contextState();
        const gate = deferred();
        const onChange = sinon.spy();
        const load = (filter, opts) => rowsFor(opts.context);
        const parsePaste = () => gate.promise;

        await render(
          <template>
            <DSelect
              @load={{load}}
              @loadContext={{hash categoryId=state.categoryId}}
              @minChars={{minChars}}
              @multiple={{true}}
              @onChange={{onChange}}
              @parsePaste={{parsePaste}}
            />
          </template>
        );
        await dSelect().open();
        const data = new DataTransfer();
        data.setData("text/plain", "Cat 1 A|Cat 1 B");
        find("[role='combobox']").dispatchEvent(
          new ClipboardEvent("paste", {
            clipboardData: data,
            bubbles: true,
            cancelable: true,
          })
        );
        try {
          state.categoryId = 2;
          await rerender();
        } finally {
          gate.resolve(rowsFor({ categoryId: 1 }));
          await settled();
        }

        assert.true(
          onChange.notCalled,
          "nothing from the old context is added"
        );
        assert.deepEqual(
          optionLabels(),
          minChars ? [] : ["Cat 2 A", "Cat 2 B"],
          "the list shows no row from the old context"
        );
      });
    }

    test("a context reload while open announces the new list", async function (assert) {
      disableClearA11yAnnouncementsInTests();
      const state = contextState();
      const load = (filter, opts) =>
        opts.context.categoryId === 1
          ? rowsFor(opts.context)
          : [...rowsFor(opts.context), { id: "x", name: "Extra" }];

      await render(
        <template>
          <A11yLiveRegions />
          <DSelect
            @load={{load}}
            @loadContext={{hash categoryId=state.categoryId}}
            @variant="button"
          />
        </template>
      );
      await dSelect().open();

      state.categoryId = 2;
      await settled();

      assert
        .dom("#a11y-announcements-polite")
        .hasText("3 results", "the same query, reloaded, is counted again");
    });
  }
);

/** Presses a key synchronously, without waiting for the pending load to settle. */
function pressKey(selector, key) {
  find(selector).dispatchEvent(
    new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true })
  );
}

function pressEnter(selector) {
  pressKey(selector, "Enter");
}

/** Waits for the polite region to say something, without settling. */
async function politeIncludes(text) {
  await waitUntil(
    () =>
      document
        .querySelector("#a11y-announcements-polite")
        ?.textContent.includes(text),
    { timeout: 3000, timeoutMessage: `polite region never said "${text}"` }
  );
}

module(
  "Integration | ui-kit | select | DSelect | Enter while loading",
  function (hooks) {
    setupRenderingTest(hooks);

    test("Enter during a pending query selects nothing and says so", async function (assert) {
      disableClearA11yAnnouncementsInTests();
      const pending = deferred();
      const onChange = sinon.spy();
      const asked = [];
      const load = (filter) => {
        asked.push(filter);
        return filter === "ba"
          ? pending.promise
          : [
              { id: 1, name: "Apple" },
              { id: 2, name: "Banana" },
            ];
      };

      await render(
        <template>
          <A11yLiveRegions />
          <DSelect @load={{load}} @onChange={{onChange}} />
        </template>
      );
      await click("[role='combobox']");
      const typing = fillIn("[role='combobox']", "ba");
      try {
        // The arrow-onto-a-retained-row case is pinned deterministically by the static-root
        // test below; here no row is active, so the controller's own hold answers.
        await waitUntil(() => asked.includes("ba"));
        pressEnter("[role='combobox']");

        assert.true(onChange.notCalled, "a retained row is never selected");
        await politeIncludes("Still loading");
        assert
          .dom("#a11y-announcements-polite")
          .includesText("Still loading", "the held Enter is announced");
      } finally {
        pending.resolve([{ id: 3, name: "Bacon" }]);
        await typing;
        await settled();
      }

      await triggerKeyEvent("[role='combobox']", "keydown", "Enter");
      assert.true(onChange.calledOnce, "Enter works once the query settles");
      assert.strictEqual(
        onChange.lastCall.args[0],
        3,
        "and picks the row now shown"
      );
    });

    test("the button variant's filter holds Enter while loading", async function (assert) {
      disableClearA11yAnnouncementsInTests();
      const pending = deferred();
      const onChange = sinon.spy();
      const asked = [];
      const load = (filter) => {
        asked.push(filter);
        return filter === "ba" ? pending.promise : [{ id: 1, name: "Apple" }];
      };

      await render(
        <template>
          <A11yLiveRegions />
          <DSelect @load={{load}} @onChange={{onChange}} @variant="button" />
        </template>
      );
      await dSelect().open();
      const typing = fillIn(".d-select__filter", "ba");
      try {
        await waitUntil(() => asked.includes("ba"));
        pressEnter(".d-select__filter");
        assert.true(onChange.notCalled, "nothing is picked");
        await politeIncludes("Still loading");
        assert
          .dom("#a11y-announcements-polite")
          .includesText("Still loading", "the held Enter is announced");
      } finally {
        pending.resolve([]);
        await typing;
        await settled();
      }
    });

    test("typing or clearing the search during a context reload brings back no row from the old context", async function (assert) {
      const state = contextState();
      const onChange = sinon.spy();
      const pending = [];
      let answerAll = false;
      const load = (filter, opts) => {
        if (answerAll) {
          return Promise.resolve(rowsFor(opts.context));
        }
        if (opts.context?.categoryId === 1) {
          return rowsFor(opts.context);
        }
        const gate = deferred();
        pending.push(gate);
        return gate.promise;
      };
      const type = (text) => {
        const field = find("[role='combobox']");
        field.value = text;
        field.dispatchEvent(new Event("input", { bubbles: true }));
      };
      // Reads before the loading feedback, which tests shorten to a few milliseconds, would
      // replace the rows anyway.
      const beforeFeedback = () =>
        new Promise((resolve) => setTimeout(resolve, 0));
      const answerPending = async () => {
        answerAll = true;
        pending.splice(0).forEach((gate) => gate.resolve(rowsFor(state)));
        await settled();
        answerAll = false;
      };

      await render(
        <template>
          <DSelect
            @load={{load}}
            @loadContext={{hash categoryId=state.categoryId}}
            @onChange={{onChange}}
          />
        </template>
      );
      await dSelect().open();

      state.categoryId = 2;
      try {
        await waitUntil(() => pending.length === 1, {
          timeout: 3000,
          timeoutMessage: "the context change never re-queried",
        });
        type("1");
        await beforeFeedback();

        assert.false(
          optionLabels().some((label) => label.startsWith("Cat 1")),
          "the old context's rows don't return for the typed search"
        );
        findAll("[role='option']")
          .find((option) => option.textContent.includes("Cat 1"))
          ?.click();
        assert.true(onChange.notCalled, "nor can one be clicked");

        type("");
        await beforeFeedback();
        assert.false(
          optionLabels().some((label) => label.startsWith("Cat 1")),
          "nor do they return once the search is cleared"
        );

        await answerPending();
        type("2");
        await beforeFeedback();
        assert.deepEqual(
          optionLabels(),
          ["Cat 2 A", "Cat 2 B"],
          "once the new context has answered, typing keeps its rows while the search loads"
        );
      } finally {
        await answerPending();
      }
    });

    test("a pick that clears the search and changes the context leaves no old row to pick", async function (assert) {
      const picked = tracked([]);
      const pending = deferred();
      const changes = [];
      const load = (filter, opts) =>
        opts.context.picked.length
          ? pending.promise
          : Promise.resolve(rowsFor({ categoryId: 1 }));
      const onChange = (value) => {
        changes.push(value);
        picked.value = value;
      };

      await render(
        <template>
          <DSelect
            @load={{load}}
            @loadContext={{hash picked=picked.value}}
            @multiple={{true}}
            @onChange={{onChange}}
            @value={{picked.value}}
          />
        </template>
      );
      await dSelect().open();
      await fillIn("[role='combobox']", "Cat");

      try {
        findAll("[role='option']")
          .find((option) => option.textContent.includes("Cat 1 A"))
          .click();
        await rerender();

        findAll("[role='option']")
          .find((option) => option.textContent.includes("Cat 1 B"))
          ?.click();
        assert.deepEqual(
          changes,
          [["1-a"]],
          "no row from the old context can be picked while the new one loads"
        );
      } finally {
        pending.resolve(rowsFor({ categoryId: 2 }));
        await settled();
      }
    });

    test("a context reload leaves no row from the old context to pick", async function (assert) {
      const state = contextState();
      const pending = deferred();
      const onChange = sinon.spy();
      const contexts = [];
      const load = (filter, opts) => {
        contexts.push(opts.context?.categoryId);
        return opts.context?.categoryId === 2
          ? pending.promise
          : rowsFor({ categoryId: 1 });
      };

      await render(
        <template>
          <DSelect
            @load={{load}}
            @loadContext={{hash categoryId=state.categoryId}}
            @onChange={{onChange}}
            @variant="static"
          />
        </template>
      );
      await dSelect().open();
      await triggerKeyEvent("[role='combobox']", "keydown", "ArrowDown");
      assert
        .dom("[role='option'].--active")
        .exists("precondition: a row is highlighted");

      state.categoryId = 2;
      try {
        await waitUntil(() => contexts.includes(2), {
          timeout: 3000,
          timeoutMessage: "the context change never re-queried",
        });
        pressEnter("[role='combobox']");
        assert.true(
          onChange.notCalled,
          "a row from the old context is not picked"
        );

        findAll("[role='option']")
          .find((option) => option.textContent.includes("Cat 1"))
          ?.click();
        assert.true(onChange.notCalled, "nor can one be clicked");
        assert.false(
          optionLabels().some((label) => label.startsWith("Cat 1")),
          "the old context's rows are gone while the new ones load"
        );
      } finally {
        pending.resolve(rowsFor({ categoryId: 2 }));
        await settled();
      }
    });

    for (const list of [false, true]) {
      test(`Enter before the first page lands says it is still loading${list ? ", also in DSelectList" : ""}`, async function (assert) {
        disableClearA11yAnnouncementsInTests();
        const pending = deferred();
        const onChange = sinon.spy();
        const load = () => pending.promise;

        // DSelectList loads as it renders, so neither waits for the held page here.
        const rendering = render(
          <template>
            <A11yLiveRegions />
            {{#if list}}
              <DSelectList
                @load={{load}}
                @onChange={{onChange}}
                @texts={{hash ariaLabel="Fruit"}}
              />
            {{else}}
              <DSelect @load={{load}} @onChange={{onChange}} />
            {{/if}}
          </template>
        );
        const input = list ? ".d-select__filter" : "[role='combobox']";
        await waitUntil(() => find(input));
        const opening = list ? focus(input) : click(input);
        try {
          await waitUntil(() => find(".d-select__listbox.--loading"));
          pressEnter(input);
          assert.true(onChange.notCalled);
          await politeIncludes("Still loading");
          assert
            .dom("#a11y-announcements-polite")
            .includesText("Still loading", "even with no row to hold");
        } finally {
          pending.resolve([{ id: 1, name: "Apple" }]);
          await rendering;
          await opening;
          await settled();
        }
      });
    }

    test("a local source never holds Enter", async function (assert) {
      const onChange = sinon.spy();
      const items = [
        { id: 1, name: "Apple" },
        { id: 2, name: "Banana" },
      ];

      await render(
        <template>
          <DSelect @onChange={{onChange}} @options={{items}} />
        </template>
      );
      await click("[role='combobox']");
      await fillIn("[role='combobox']", "ban");
      await triggerKeyEvent("[role='combobox']", "keydown", "Enter");

      assert.strictEqual(onChange.lastCall?.args[0], 2, "Banana is picked");
    });
  }
);
