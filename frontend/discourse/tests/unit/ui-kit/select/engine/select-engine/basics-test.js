import { destroy } from "@ember/destroyable";
import { trackedArray, trackedObject } from "@ember/reactive/collections";
import { settled } from "@ember/test-helpers";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import {
  controlledEngine,
  extendSelects,
} from "discourse/tests/helpers/ui-kit/select/select-extension-helpers";
import SelectEngine, {
  selectOption,
} from "discourse/ui-kit/select/select-engine";

module(
  "Unit | ui-kit | select | SelectEngine | maximum diagnostics",
  function (hooks) {
    setupTest(hooks);

    let warnStub;

    hooks.beforeEach(function () {
      warnStub = sinon.stub(console, "warn");
    });

    hooks.afterEach(function () {
      warnStub.restore();
    });

    const capWarnings = () =>
      warnStub
        .getCalls()
        .filter((call) => String(call.args[0]).includes("@maximum={{false}}"));

    test("static caps warn only for invalid numbers, including NaN", function (assert) {
      for (const [maximum, normalized, warnings] of [
        [undefined, null, 0],
        [false, null, 0],
        [1, 1, 0],
        [2.9, 2, 0],
        [Infinity, Infinity, 0],
        [0, null, 1],
        [-1, null, 1],
        [NaN, null, 1],
        [-Infinity, null, 1],
        [0.5, null, 1],
      ]) {
        warnStub.resetHistory();
        const engine = new SelectEngine({ multiple: true, maximum });

        assert.strictEqual(engine.maximum, normalized, `${maximum} normalizes`);
        assert.strictEqual(
          engine.maximum,
          normalized,
          `${maximum} stays normalized`
        );
        assert.strictEqual(
          capWarnings().length,
          warnings,
          `${maximum} warns at most once on repeated reads`
        );
      }
    });

    test("live caps warn on the first invalid value and only once per engine", function (assert) {
      let maximum = 3.9;
      const engine = new SelectEngine({
        multiple: true,
        get maximum() {
          return maximum;
        },
      });

      assert.strictEqual(engine.maximum, 3, "a fractional cap is floored");
      maximum = false;
      assert.strictEqual(
        engine.maximum,
        null,
        "a changed value is read on the next access"
      );
      assert.strictEqual(
        capWarnings().length,
        0,
        "valid reads do not consume a warning"
      );

      for (maximum of [NaN, 0, -2, false]) {
        assert.strictEqual(engine.maximum, null, `${maximum} removes the cap`);
        assert.strictEqual(
          capWarnings().length,
          1,
          "later reads never warn again"
        );
      }

      maximum = 4;
      assert.strictEqual(
        engine.maximum,
        4,
        "a valid cap still applies after warning"
      );
      const other = new SelectEngine({ multiple: true, maximum: NaN });
      assert.strictEqual(
        other.maximum,
        null,
        "another engine normalizes independently"
      );
      assert.strictEqual(
        capWarnings().length,
        2,
        "another engine has its own warning"
      );
    });
  }
);
/** The records behind the options a source or `loadOptions` returned. */
const recordsOf = (options) => options.map((option) => option.record);
/** A promise with its resolve and reject exposed, so a test controls when work settles. */
function deferred() {
  let resolve, reject;
  const promise = new Promise((res, rej) => {
    resolve = res;
    reject = rej;
  });
  return { promise, resolve, reject };
}
module("Unit | ui-kit | select | SelectEngine", function (hooks) {
  setupTest(hooks);

  module("single-select (controlled)", function () {
    test("selecting emits (value, item) and the engine reflects it", function (assert) {
      const { engine, changes } = controlledEngine();
      const a = { id: 1, name: "A" };
      const b = { id: 2, name: "B" };

      engine.select(a);
      engine.select(b);

      assert.strictEqual(
        engine.value,
        2,
        "the engine reflects the parent value"
      );
      assert.deepEqual(
        changes.at(-1).slice(0, 2),
        [2, b],
        "onChange receives the id and the item (not an array)"
      );
    });

    test("value is null with no selection", function (assert) {
      assert.strictEqual(controlledEngine().engine.value, null);
    });

    test("deselect of the held value and clear emit null, unless clearMode is never; any other deselect nothing", function (assert) {
      const { engine, changes } = controlledEngine({ value: 5 });
      engine.deselect({ id: 6 });
      assert.strictEqual(changes.length, 0, "a value not held is no change");

      const multi = controlledEngine({ multiple: true, value: [5] });
      multi.engine.deselect({ id: 6 });
      assert.strictEqual(
        multi.changes.length,
        0,
        "nor is it in a multi-select"
      );

      engine.deselect({ id: 5 });
      assert.deepEqual(
        changes.at(-1).slice(0, 2),
        [null, null],
        "deselecting the held value emits a null value"
      );
      engine.clear();
      assert.deepEqual(
        changes.at(-1).slice(0, 2),
        [null, null],
        "clear emits a null value"
      );

      const kept = controlledEngine({ clearMode: "never", value: 5 });
      kept.engine.deselect({ id: 5 });
      kept.engine.clear();
      assert.strictEqual(
        kept.changes.length,
        0,
        'clearMode "never" keeps the value against code too'
      );
    });

    test("reports what left and what was picked after the change, and a re-pick alone", function (assert) {
      const a = { id: 1, name: "A" };
      const b = { id: 2, name: "B" };
      const log = [];
      const { engine } = controlledEngine({
        value: 1,
        options: [a, b],
        noneOption: true,
        afterChange: (value) => log.push(["change", value]),
        onSelect: (value, record) => log.push(["select", value, record]),
        onDeselect: (value, record, change) =>
          log.push(["deselect", value, record, change.reason]),
      });

      const none = engine.buildRows([a, b]).find((row) => row.option.none);
      engine.select(b);
      engine.select(b);
      engine.select(none.option);
      engine.select(none.option);

      assert.deepEqual(log, [
        ["change", 2],
        ["deselect", 1, a, undefined],
        ["select", 2, b],
        ["select", 2, b],
        ["change", null],
        ["deselect", 2, b, undefined],
      ]);

      log.length = 0;
      engine.select(a);
      assert.deepEqual(
        log,
        [
          ["change", 1],
          ["select", 1, a],
        ],
        "picking from empty deselects nothing"
      );
    });
  });

  module("multi-select (controlled)", function () {
    test("select appends, toggle deselects; value is an id array", function (assert) {
      const { engine, changes } = controlledEngine({ multiple: true });
      const a = { id: 1 };
      const b = { id: 2 };

      engine.select(a);
      engine.select(b);
      assert.deepEqual([...engine.value], [1, 2], "value is the id array");
      assert.deepEqual(
        changes.at(-1).slice(0, 2),
        [
          [1, 2],
          [a, b],
        ],
        "onChange receives the id array and the item array"
      );

      engine.toggle(a);
      assert.deepEqual(
        [...engine.value],
        [2],
        "toggling a selected item removes it"
      );
      assert.true(engine.isSelected(b));
      assert.false(engine.isSelected(a));
    });

    test("reports picks and removals as arrays, one call per change", function (assert) {
      const a = { id: 1, name: "A" };
      const b = { id: 2, name: "B" };
      const c = { id: 3, name: "C" };
      const log = [];
      const { engine } = controlledEngine({
        multiple: true,
        value: [1, 2],
        options: [a, b, c],
        lockedValues: [1],
        onSelect: (values, records) => log.push(["select", values, records]),
        onDeselect: (values, records, change) =>
          log.push(["deselect", values, records, change.reason]),
      });

      engine.select(c);
      engine.toggle(b);
      engine.select(b);
      engine.clear();

      assert.deepEqual(log, [
        ["select", [3], [c]],
        ["deselect", [2], [b], undefined],
        ["select", [2], [b]],
        ["deselect", [3, 2], [c, b], "clear"],
      ]);
    });

    for (const multiple of [true, false]) {
      test(`reports a removed value known only through resolution with its record (multiple: ${multiple})`, async function (assert) {
        const a = { id: 1, name: "A" };
        const resolved = { id: 9, name: "Resolved" };
        const deselected = [];
        const { engine } = controlledEngine({
          multiple,
          value: multiple ? [9] : 9,
          options: [a],
          resolveValue: async (id) => (id === resolved.id ? resolved : null),
          onDeselect: (values, records) => deselected.push([values, records]),
        });
        assert.deepEqual(
          await engine.resolveSelection(engine.value),
          multiple ? [resolved] : resolved,
          "the held value resolves"
        );

        if (multiple) {
          engine.deselect(resolved);
        } else {
          engine.select(a);
        }

        assert.deepEqual(
          deselected,
          [multiple ? [[9], [resolved]] : [9, resolved]],
          "the departing value keeps the record it resolved to"
        );
      });
    }

    for (const multiple of [true, false]) {
      test(`reports a removed value with its record's type (multiple: ${multiple})`, function (assert) {
        const nine = { id: 9, name: "Nine" };
        const deselected = [];
        const { engine } = controlledEngine({
          multiple,
          // The parent holds the id as a string, as a form field or a URL gives it.
          value: multiple ? ["9"] : "9",
          options: [nine],
          onDeselect: (values) => deselected.push(values),
        });

        engine.clear();

        assert.deepEqual(
          deselected,
          [multiple ? [9] : 9],
          "the value is typed like the record's, as onChange and onSelect give it"
        );
      });
    }

    test("deselectLast drops the last value; a no-op when empty", function (assert) {
      const { engine, changes } = controlledEngine({
        multiple: true,
        value: [1, 2, 3],
      });
      engine.deselectLast();
      assert.deepEqual(
        changes.at(-1)[0],
        [1, 2],
        "the last selected value is removed"
      );

      const empty = controlledEngine({ multiple: true, value: [] });
      empty.engine.deselectLast();
      assert.strictEqual(
        empty.changes.length,
        0,
        "no change is emitted for an empty selection"
      );
    });
  });

  test("selecting requests close in a single-select and not in a multi-select", function (assert) {
    for (const [name, multiple, expected] of [
      ["single-select", false, 1],
      ["multi-select", true, 0],
    ]) {
      let closed = 0;
      const { engine } = controlledEngine({
        multiple,
        requestClose: () => closed++,
      });

      engine.select({ id: 1 });
      assert.strictEqual(
        closed,
        expected,
        `${name}: ${multiple ? "stays open" : "closes"} on select`
      );
    }
  });

  test("isSelected compares by valueField against the controlled value", function (assert) {
    const single = controlledEngine({ valueField: "slug", value: "x" }).engine;
    assert.true(single.isSelected({ slug: "x", name: "X" }));
    assert.false(single.isSelected({ slug: "y" }));

    const multi = controlledEngine({ multiple: true, value: [1, 2] }).engine;
    assert.true(multi.isSelected({ id: 2 }));
    assert.false(multi.isSelected({ id: 3 }));
  });

  test("activate runs an action option's onSelect instead of selecting it", function (assert) {
    let ran = 0;
    let received;
    const { engine, changes } = controlledEngine();
    engine.activate(
      selectOption(
        { id: "act" },
        {
          onSelect: (_record, control) => {
            ran++;
            received = control;
          },
        }
      )
    );

    assert.strictEqual(ran, 1, "the action callback runs");
    assert.strictEqual(changes.length, 0, "an action item never emits a value");
    assert.strictEqual(
      received,
      engine.control,
      "the callback gets the control handle"
    );
  });

  test("the control does nothing once the engine is destroyed", function (assert) {
    let closes = 0;
    const { engine, changes } = controlledEngine({
      options: [{ id: 1, name: "One" }],
      requestClose: () => closes++,
    });
    const control = engine.control;

    destroy(engine);
    control.select({ id: 1, name: "One" });
    control.close();

    assert.strictEqual(changes.length, 0, "a late select emits nothing");
    assert.strictEqual(closes, 0, "a late close requests nothing");
  });

  // A consumer that turns `@multiple` off can leave an array in `@value`; single mode reads it
  // without rewriting the parent's value.
  module("arity flip (multiple → single)", function () {
    const items = [
      { id: 1, name: "One" },
      { id: 2, name: "Two" },
    ];

    function flipped(value) {
      let multiple = true;
      const { engine, changes } = controlledEngine({
        options: items,
        value,
        get multiple() {
          return multiple;
        },
      });
      multiple = false;
      return { engine, changes };
    }

    test("an empty held array reads as no value", function (assert) {
      const { engine, changes } = flipped([]);

      assert.strictEqual(engine.value, null, "the value is null");
      assert.false(engine.hasValue, "nothing counts as selected");
      assert.strictEqual(
        engine.resolveSelection([]),
        undefined,
        "the trigger resolves to its empty state"
      );
      assert.strictEqual(changes.length, 0, "the parent's value is left alone");
    });

    test("a single held value carries over", function (assert) {
      const { engine, changes } = flipped([2]);

      assert.strictEqual(engine.value, 2, "the value is the held id");
      assert.strictEqual(
        engine.resolveSelection([2])?.name,
        "Two",
        "the trigger resolves the held id, not the array"
      );
      assert.strictEqual(changes.length, 0, "the parent's value is left alone");
    });

    test("several held values assert", function (assert) {
      const { engine } = flipped([1, 2]);

      assert.throws(
        () => engine.value,
        /single-select/,
        "reading the value asserts"
      );
      assert.throws(
        () => engine.resolveSelection([1, 2]),
        /single-select/,
        "resolving the trigger asserts"
      );
    });
  });

  module("buildRows", function () {
    test("keeps already-selected items in multi-select, flagged selected", function (assert) {
      const { engine } = controlledEngine({ multiple: true, value: [1] });

      const items = engine.buildRows([{ id: 1 }, { id: 2 }]);
      assert.deepEqual(
        items.map((d) => d.value),
        [1, 2],
        "selected items stay in the list (kept, not filtered)"
      );
      assert.true(items[0].flags.selected, "the selected item is flagged");
      assert.false(
        items[1].flags.selected,
        "an unselected item is not flagged"
      );
    });

    test("describeRecords carries keyed records while held resolved options report unresolved state", function (assert) {
      const engine = new SelectEngine();

      const [normal] = engine.describeRecords([{ id: 5, name: "Five" }]);
      assert.strictEqual(normal.value, 5, "value comes from the id field");
      assert.strictEqual(normal.key, "5", "key is the normalized value");
      assert.strictEqual(
        normal.record.name,
        "Five",
        "the raw item passes through"
      );
      assert.false(
        engine.heldOption(normal.record)?.unresolved,
        "the held resolved option reports a resolved record"
      );

      const [unresolved] = engine.describeRecords([engine.resolveSelection(9)]);
      assert.true(
        engine.heldOption(unresolved.record)?.unresolved,
        "the held resolved option reports an unresolved fallback outside the descriptor"
      );
    });

    test("normalizes each option into a { key, value, record, option, flags } row", function (assert) {
      const apple = { id: 1, name: "Apple" };
      const { engine } = controlledEngine({ value: 2 });

      const [first, second] = engine.buildRows([
        selectOption(apple, { disabled: true }),
        { id: 2, name: "B" },
      ]);
      assert.strictEqual(first.key, "1", "key is the normalized value");
      assert.strictEqual(first.value, 1, "value is the raw id");
      assert.strictEqual(
        first.record,
        apple,
        "record is the raw model (by identity)"
      );
      assert.false(
        first.flags.selected,
        "an unselected row is not flagged selected"
      );
      assert.true(first.flags.disabled, "the disabled setting reaches flags");
      assert.true(
        second.flags.selected,
        "the row matching @value is flagged selected"
      );
    });

    test("prepends a create item when allowed and there is no exact match", function (assert) {
      const engine = new SelectEngine({
        allowCreate: true,
        createOption: (filter) => ({
          id: filter,
          name: filter,
          __create: true,
        }),
      });
      engine.setFilter("new-tag");

      const items = engine.buildRows([{ id: 1, name: "existing" }]);
      assert.true(items[0].flags.create, "the first item is the create item");
      assert.strictEqual(items[0].record.name, "new-tag");
    });

    test("does not offer create when an option's label, a held value or an extra option already matches", function (assert) {
      const engine = new SelectEngine({
        allowCreate: true,
        createOption: (filter) => ({ id: filter, __create: true }),
      });
      engine.setFilter("apple");

      const items = engine.buildRows([{ id: 1, name: "apple" }]);
      assert.false(
        items.some((d) => d.flags.create),
        "no create item when the term already matches an item"
      );

      const labelled = engine.buildRows([
        selectOption({ id: 2, name: "fruit-2" }, { label: "Apple" }),
      ]);
      assert.false(
        labelled.some((d) => d.flags.create),
        "no create item when the term matches the label the option shows"
      );

      const relabelled = new SelectEngine({
        allowCreate: true,
        createOption: (filter) => ({ id: filter, name: filter }),
        valueRecords: [
          selectOption({ id: 3, name: "fruit-3" }, { label: "Apple" }),
        ],
      });
      relabelled.setFilter("apple");
      assert.deepEqual(
        relabelled
          .buildRows([{ id: 3, name: "fruit-3" }])
          .map((row) => row.resolved.label),
        ["Apple"],
        "nor when another source gives the row that label"
      );
      relabelled.setFilter("fruit-3");
      assert.true(
        relabelled.buildRows([{ id: 3, name: "fruit-3" }])[0].flags.create,
        "a name the row doesn't show can be created"
      );

      const held = new SelectEngine({
        multiple: true,
        value: ["foo"],
        allowCreate: true,
        createOption: (filter) => ({ id: filter, name: filter }),
        extraOptions: () => [{ id: "bar", name: "Everything" }],
      });
      held.setFilter("foo");
      assert.false(
        held.buildRows([]).some((d) => d.flags.create),
        "no create item for a value already held"
      );
      held.setFilter("bar");
      assert.false(
        held.buildRows([]).some((d) => d.flags.create),
        "no create item whose key an extra option already uses"
      );
    });

    test("prepends special items", function (assert) {
      const none = { id: null, name: "None", __special: true };
      const engine = new SelectEngine({ extraOptions: () => [none] });

      const items = engine.buildRows([{ id: 1 }]);
      assert.true(items[0].record.__special, "special items lead the list");
      assert.deepEqual(
        items.map((d) => d.value),
        [null, 1]
      );
    });
  });

  module("data source", function () {
    test("filters a client snapshot outside loadOptions", function (assert) {
      const engine = new SelectEngine({
        options: [
          { id: 1, name: "Apple" },
          { id: 2, name: "Banana" },
        ],
      });
      engine.setFilter("ban");

      assert.deepEqual(
        engine.filteredOptions.map((i) => i.record.id),
        [2],
        "only the matching resolved option enters the displayed list"
      );
      assert.deepEqual(
        engine.loadOptions(engine.loadContext).map((input) => input.record.id),
        [1, 2],
        "the loader snapshot carries the corpus without reading display labels"
      );
      assert.false(engine.isAsync, "a client source is not async");
    });

    test("loadOptions delegates to load for a server source, forwarding the signal", async function (assert) {
      const calls = [];
      const engine = new SelectEngine({
        load: (filter, opts) => {
          calls.push([filter, opts]);
          return Promise.resolve([]);
        },
      });
      engine.setFilter("q");

      const controller = new AbortController();
      engine.loadOptions(engine.loadContext, { signal: controller.signal });
      await Promise.resolve();

      assert.strictEqual(calls[0][0], "q", "load receives the live filter");
      assert.strictEqual(
        calls[0][1].signal,
        controller.signal,
        "load receives the abort signal"
      );
      assert.true(engine.isAsync, "a load source is async");
    });

    // Closing the panel aborts its request. Reopening before that settles must ask again.
    test("reopening after an aborted in-flight load asks again instead of answering empty", async function (assert) {
      const releases = [];
      const engine = new SelectEngine({
        load: () => new Promise((resolve) => releases.push(resolve)),
      });
      engine.setFilter("q");

      const closing = new AbortController();
      const first = engine.loadOptions(engine.loadContext, {
        signal: closing.signal,
      });
      await Promise.resolve();
      assert.strictEqual(
        releases.length,
        1,
        "opening issues the first request"
      );
      assert.strictEqual(
        typeof first?.then,
        "function",
        "the first open waits on that request"
      );

      // The panel closes mid-flight, then reopens before the abort has settled.
      closing.abort();
      const reopened = new AbortController();
      const second = engine.loadOptions(engine.loadContext, {
        signal: reopened.signal,
      });
      await Promise.resolve();

      assert.strictEqual(
        releases.length,
        2,
        "reopening issues a fresh request rather than reusing the abandoned one"
      );
      assert.strictEqual(
        typeof second?.then,
        "function",
        "the reopened panel waits on a request instead of being handed an empty list"
      );

      // The abandoned request settling must not win over the live one.
      releases[0]([{ id: 1, name: "Stale" }]);
      releases[1]([{ id: 2, name: "Fresh" }]);

      assert.deepEqual(
        (await second).map((option) => option.record.id),
        [2],
        "the reopened panel receives the rows its own request returned"
      );
    });

    // Returning to a filter that already settled must re-fetch, because the reset emptied its rows.
    test("returning to an already-settled filter fetches again instead of answering empty", async function (assert) {
      let calls = 0;
      const engine = new SelectEngine({
        load: () => {
          calls++;
          return Promise.resolve([{ id: 1, name: "One" }]);
        },
      });

      // The panel opens on the empty filter and its first page settles.
      await engine.loadOptions(engine.loadContext);
      assert.strictEqual(calls, 1, "opening issues the first request");

      // The reader types, then closes — which restores the empty filter. Both transitions reset
      // the source, so the rows that answered the empty filter are gone.
      engine.setFilter("q");
      engine.setFilter("");

      const rows = await engine.loadOptions(engine.loadContext);

      assert.strictEqual(
        calls,
        2,
        "reopening re-asks rather than reusing an accumulator that was emptied"
      );
      assert.deepEqual(
        rows.map((option) => option.record.id),
        [1],
        "the reopened panel shows rows rather than an empty result"
      );
    });

    test("reload changes loadContext identity so DAsyncContent re-fetches", function (assert) {
      const engine = new SelectEngine({ load: () => Promise.resolve([]) });

      const before = engine.loadContext;
      assert.strictEqual(before, engine.loadContext, "stable while unchanged");

      engine.reload();
      assert.notStrictEqual(
        before,
        engine.loadContext,
        "reload() invalidates the context"
      );
    });
  });

  module("selected-value resolution", function () {
    test("resolves synchronously from `valueRecords`", function (assert) {
      const item = { id: 5, name: "Five" };
      const engine = new SelectEngine({ valueRecords: item });

      assert.strictEqual(
        engine.resolveSelection(5),
        item,
        "a known item resolves synchronously (no promise, no skeleton)"
      );
    });

    test("resolves via resolveValue, caches the result, and leaves an answer for another id unresolved", async function (assert) {
      let calls = 0;
      const engine = new SelectEngine({
        resolveValue: (value) => {
          calls++;
          return Promise.resolve({
            id: value === 8 ? 9 : value,
            name: `n${value}`,
          });
        },
      });

      const other = await engine.resolveSelection(8);
      assert.true(
        engine.isUnresolvedRecord(other),
        "an answer for another id does not stand for the requested one"
      );

      const pending = engine.resolveSelection(7);
      assert.strictEqual(
        typeof pending?.then,
        "function",
        "an unknown value returns a promise"
      );
      const item = await pending;
      assert.strictEqual(item.name, "n7");

      const again = engine.resolveSelection(7);
      assert.strictEqual(again, item, "a resolved value is cached (sync hit)");
      assert.strictEqual(calls, 2, "resolveValue is not called again");
    });

    test("yields an unresolved fallback for a held value that cannot resolve", function (assert) {
      const engine = new SelectEngine();
      const item = engine.resolveSelection(9);
      assert.true(
        engine.isUnresolvedRecord(item),
        "a held id with no resolver becomes a fallback, never undefined"
      );
      assert.strictEqual(
        item.id,
        9,
        "the fallback carries the value on the valueField"
      );
    });

    test("resolves a value from rows a server source already loaded", async function (assert) {
      let fetches = 0;
      const engine = new SelectEngine({
        load: () =>
          Promise.resolve([
            { id: 1, name: "Apple" },
            { id: 2, name: "Banana" },
          ]),
        resolveValue: (value) => {
          fetches++;
          return Promise.resolve({ id: value, name: "fetched" });
        },
      });

      await engine.loadOptions(engine.loadContext);

      assert.strictEqual(
        engine.resolveSelection(2)?.name,
        "Banana",
        "an accumulated row resolves the value without a fetch"
      );
      assert.strictEqual(
        fetches,
        0,
        "no resolveValue request for a row already loaded"
      );
    });

    test("picking an item caches it so the trigger resolves synchronously", function (assert) {
      const { engine } = controlledEngine({ load: () => Promise.resolve([]) });
      const topic = { id: 42, name: "Saved topic" };

      engine.select(topic);
      assert.strictEqual(
        engine.resolveSelection(42),
        topic,
        "the just-picked item resolves from cache (no fetch)"
      );
    });
  });

  module("unresolved fallback & batch resolution", function () {
    test("a rejecting or throwing resolver yields fallbacks and logs, never rejects or throws", async function (assert) {
      const logged = sinon.stub(console, "error");
      const throws = (message) => () => {
        throw new Error(message);
      };
      for (const { name, args, value, sync } of [
        {
          name: "a rejecting resolveValue",
          args: { resolveValue: () => Promise.reject(new Error("403")) },
          value: 7,
        },
        {
          name: "a rejecting batch",
          args: {
            multiple: true,
            resolveValues: () => Promise.reject(new Error("boom")),
          },
          value: [4, 5],
        },
        {
          name: "a synchronously throwing resolveValue",
          args: { resolveValue: throws("sync boom") },
          value: 7,
          sync: true,
        },
        {
          name: "a synchronously throwing resolveValues",
          args: { multiple: true, resolveValues: throws("sync boom") },
          value: [4, 5],
          sync: true,
        },
      ]) {
        const engine = new SelectEngine(args);
        const result = engine.resolveSelection(value);
        assert.strictEqual(
          typeof result?.then === "function",
          !sync,
          `${name}: answers ${sync ? "synchronously" : "through a promise"}`
        );
        const items = [].concat(sync ? result : await result);

        assert.true(
          items.every((item) => engine.isUnresolvedRecord(item)),
          `${name}: every uncached id degrades to a fallback instead of escaping`
        );
        assert.deepEqual(
          items.map((item) => item.id),
          [].concat(value),
          `${name}: each fallback carries its value`
        );
        assert.true(logged.called, `${name}: development logs the failure`);
        logged.resetHistory();
      }
    });

    test("multi resolves the uncached ids in a single batch call", async function (assert) {
      const calls = [];
      const engine = new SelectEngine({
        multiple: true,
        valueRecords: [{ id: 1, name: "One" }], // resolves synchronously via valueRecords
        resolveValues: (values) => {
          calls.push(values);
          return Promise.resolve([{ id: 2, name: "Two" }]); // id 3 omitted
        },
      });

      const items = await engine.resolveSelection([1, 2, 3, null]);
      assert.deepEqual(
        calls,
        [[2, 3]],
        "only the uncached ids are batched, in a single call; a null is never asked about"
      );
      assert.deepEqual(
        items.map((i) => i.id),
        [1, 2, 3, null],
        "items come back in the original value order"
      );
      assert.deepEqual(
        items.map((i) => engine.isUnresolvedRecord(i)),
        [false, false, true, true],
        "the omitted id and the null become fallbacks; the rest resolve"
      );
    });

    test("a transient failure does not strand the value as unavailable", async function (assert) {
      let attempt = 0;
      const engine = new SelectEngine({
        resolveValue: (value) => {
          attempt++;
          return attempt === 1
            ? Promise.reject(new Error("offline"))
            : Promise.resolve({ id: value, name: "Recovered" });
        },
      });

      assert.true(
        engine.isUnresolvedRecord(await engine.resolveSelection(7)),
        "the first, failing resolve degrades to a fallback"
      );

      engine.reload();

      assert.strictEqual(
        (await engine.resolveSelection(7)).name,
        "Recovered",
        "reload drops the failed attempt, so it retries instead of stranding"
      );
    });

    test("local records arriving through tracked state supersede an earlier fallback", function (assert) {
      const state = trackedObject({ options: [] });
      const engine = new SelectEngine({ options: () => state.options });

      assert.true(
        engine.isUnresolvedRecord(engine.resolveSelection(3)),
        "an id absent from the list starts as a fallback"
      );

      const landed = { id: 3, name: "Landed" };
      state.options = [landed];
      assert.strictEqual(
        engine.resolveSelection(3),
        landed,
        "a tracked local arrival replaces the fallback with the actual record"
      );
      assert.strictEqual(
        engine.resolveSingleSync(3),
        landed,
        "the synchronous lookup also uses the arriving record"
      );
      assert.false(
        engine.isUnresolvedRecord(landed),
        "the arriving record is resolved"
      );
    });

    test("a single select resolves through resolveValues alone", async function (assert) {
      const calls = [];
      const engine = new SelectEngine({
        resolveValues: (values) => {
          calls.push(values);
          return Promise.resolve([{ id: 7, name: "Seven" }]);
        },
      });

      const item = await engine.resolveSelection(7);
      assert.deepEqual(calls, [[7]], "single resolves as a batch of one");
      assert.strictEqual(
        item.name,
        "Seven",
        "the batch result narrows to the single item"
      );
      assert.false(Array.isArray(item), "single never yields an array");
    });

    test("createUnresolvedRecord names the fallback with the record it returns", function (assert) {
      class Missing {
        constructor(id) {
          this.id = id;
        }

        get name() {
          return `Topic #${this.id}`;
        }
      }
      let built;
      const engine = new SelectEngine({
        createUnresolvedRecord: (value) => (built = new Missing(value)),
      });

      const item = engine.resolveSelection(123);
      assert.strictEqual(item, built, "the hook's own record is kept");
      assert.strictEqual(
        item.name,
        "Topic #123",
        "the hook names the fallback, through its getter"
      );
      assert.true(
        engine.isUnresolvedRecord(item),
        "the engine still marks it unresolved, whatever the hook returns"
      );
    });

    test("a custom fallback for another id gives way to the default one, which stays removable", async function (assert) {
      const warn = sinon.stub(console, "warn");
      const { engine, changes } = controlledEngine({
        multiple: true,
        value: [999],
        // Names the fallback but returns NO id/value field of its own.
        createUnresolvedRecord: (value) => ({ name: `Topic #${value}` }),
        resolveValues: () => Promise.reject(new Error("nope")),
      });

      const [chip] = await engine.resolveSelection([999]);
      assert.true(
        engine.isUnresolvedRecord(chip),
        "the held id becomes an unresolved fallback"
      );
      assert.strictEqual(chip.name, "999", "the default names it by its id");
      assert.true(
        warn.calledWithMatch(sinon.match(/createUnresolvedRecord/)),
        "development warns about the hook's record"
      );

      // The engine stamps the held value onto the fallback, so it keys on the value rather than its
      // position.
      const [descriptor] = engine.describeRecords([chip]);
      assert.strictEqual(
        descriptor.value,
        999,
        "the fallback carries the held value"
      );
      assert.strictEqual(
        descriptor.key,
        "999",
        "the descriptor keys on the value, not the row index"
      );

      engine.deselect(chip);
      assert.deepEqual(
        changes.at(-1)[0],
        [],
        "deselecting the unresolved chip removes its value"
      );
    });

    test("an empty multi value still yields undefined (placeholder)", function (assert) {
      assert.strictEqual(
        new SelectEngine({ multiple: true }).resolveSelection([]),
        undefined,
        "empty multi → undefined so the trigger shows its placeholder"
      );
    });
  });

  module("in-flight resolve sharing", function () {
    /** A batch resolver whose every call waits on its own deferred, recording ids and signal. */
    function gatedResolver(known) {
      const calls = [];
      const resolveValues = (values, { signal } = {}) => {
        const gate = deferred();
        calls.push({ values, signal, gate });
        signal?.addEventListener("abort", () => gate.reject(signal.reason));
        return gate.promise.then(() =>
          known.filter((item) => values.includes(item.id))
        );
      };
      return { calls, resolveValues };
    }

    const PEOPLE = [
      { id: 1, name: "One" },
      { id: 2, name: "Two" },
      { id: 3, name: "Three" },
    ];

    test("in-flight resolve: a second resolve fetches only the ids not already pending", async function (assert) {
      for (const [name, secondIds, expectedCalls, expectedNames] of [
        ["the same ids", [1, 2], [[1, 2]], ["One", "Two"]],
        ["overlapping ids", [2, 3], [[1, 2], [3]], ["Two", "Three"]],
      ]) {
        const { calls, resolveValues } = gatedResolver(PEOPLE);
        const engine = new SelectEngine({ multiple: true, resolveValues });

        const first = engine.resolveSelection([1, 2]);
        const second = engine.resolveSelection(secondIds);
        calls.forEach((call) => call.gate.resolve());

        assert.deepEqual(
          calls.map((call) => call.values),
          expectedCalls,
          `${name}: pending ids join the first request; only the rest are fetched`
        );
        assert.deepEqual(
          (await first).map((item) => item.name),
          ["One", "Two"],
          `${name}: the first caller gets the real items`
        );
        assert.deepEqual(
          (await second).map((item) => item.name),
          expectedNames,
          `${name}: the joined and the new results assemble in value order`
        );
      }
    });

    test("in-flight resolve: one caller aborting leaves the request for the other", async function (assert) {
      const { calls, resolveValues } = gatedResolver(PEOPLE);
      const engine = new SelectEngine({ multiple: true, resolveValues });
      const leaving = new AbortController();

      engine.resolveSelection([1, 2], { signal: leaving.signal });
      const staying = engine.resolveSelection([1, 2]);
      leaving.abort();

      assert.strictEqual(calls.length, 1, "one request for both callers");
      assert.false(
        calls[0].signal.aborted,
        "the shared request survives while a caller still waits"
      );

      calls[0].gate.resolve();
      assert.deepEqual(
        (await staying).map((item) => item.name),
        ["One", "Two"],
        "the remaining caller gets the real items"
      );
      await settled();
      assert.deepEqual(
        engine.resolveSelection([1, 2]).map((item) => item.name),
        ["One", "Two"],
        "the cache holds the real items, read synchronously"
      );
    });

    test("in-flight resolve: when every caller aborts, the request aborts and nothing is cached", async function (assert) {
      const { calls, resolveValues } = gatedResolver(PEOPLE);
      const engine = new SelectEngine({ multiple: true, resolveValues });
      const a = new AbortController();
      const b = new AbortController();

      const first = engine.resolveSelection([1, 2], { signal: a.signal });
      const second = engine.resolveSelection([1, 2], { signal: b.signal });
      a.abort();
      b.abort();
      await Promise.allSettled([first, second]);
      await settled();

      assert.true(
        calls[0].signal.aborted,
        "the shared request is aborted once nobody waits"
      );

      const retry = engine.resolveSelection([1, 2]);
      assert.true(
        retry instanceof Promise,
        "an aborted request recorded no fallback, so the ids resolve again"
      );
      assert.strictEqual(calls.length, 2, "the retry is a fresh request");
      calls[1].gate.resolve();
      assert.deepEqual(
        (await retry).map((item) => item.name),
        ["One", "Two"]
      );
    });

    test("in-flight resolve: a failure landing late never replaces an accepted pick", async function (assert) {
      const gate = deferred();
      const { engine } = controlledEngine({
        resolveValues: () => gate.promise,
      });
      const picked = { id: 1, name: "Picked" };

      const pending = engine.resolveSelection(1);
      engine.select(picked);
      gate.reject(new Error("offline"));
      await pending;
      await settled();

      assert.strictEqual(
        engine.resolveSelection(1),
        picked,
        "the item picked while the resolve was pending stays"
      );
    });
  });

  module("value equality (string vs number ids)", function () {
    test("matches a string value against a numeric id and vice-versa", function (assert) {
      const single = controlledEngine({ value: "2" }).engine;
      assert.true(
        single.isSelected({ id: 2 }),
        "string '2' matches numeric id 2"
      );
      assert.false(
        single.isSelected({ id: 6 }),
        "a different id is not selected"
      );
      assert.false(
        controlledEngine({ value: "5x" }).engine.isSelected({ id: 5 }),
        "a non-numeric string does not over-match"
      );

      const reverse = controlledEngine({ value: 2 }).engine;
      assert.true(
        reverse.isSelected({ id: "2" }),
        "numeric 2 matches string id '2'"
      );
    });

    test("matches mixed-type ids in multi-select and deselects by value", function (assert) {
      const { engine, changes } = controlledEngine({
        multiple: true,
        value: ["1", 2],
      });
      assert.true(
        engine.isSelected({ id: 1 }),
        "string '1' matches numeric id 1"
      );
      assert.true(
        engine.isSelected({ id: 2 }),
        "numeric 2 matches numeric id 2"
      );

      engine.deselect({ id: 1 });
      assert.deepEqual(
        changes.at(-1)[0],
        [2],
        "deselecting id 1 removes the '1' entry regardless of its type"
      );
    });

    test("dedupes repeated ids in the value and before resolving", function (assert) {
      const engine = controlledEngine({
        multiple: true,
        value: [1, 2, 2, 1],
      }).engine;
      assert.deepEqual(
        [...engine.value],
        [1, 2],
        "value collapses duplicate ids, keeping first-occurrence order"
      );

      const client = new SelectEngine({
        multiple: true,
        options: [
          { id: 1, name: "One" },
          { id: 2, name: "Two" },
        ],
      });
      const resolved = client.resolveSelection([1, 2, 2, 1]);
      assert.deepEqual(
        resolved.map((item) => item.id),
        [1, 2],
        "resolveSelection resolves one item per distinct id (no duplicate chips)"
      );
    });

    test("caches across string/number id forms without refetching", async function (assert) {
      let calls = 0;
      const engine = new SelectEngine({
        resolveValue: () => {
          calls++;
          return Promise.resolve({ id: 5, name: "Five" });
        },
      });

      const item = await engine.resolveSelection("5");
      assert.strictEqual(item.name, "Five");
      assert.strictEqual(
        engine.resolveSelection(5),
        item,
        "the numeric form hits the cache populated by the string form"
      );
      assert.strictEqual(calls, 1, "resolveValue is not called a second time");
    });

    test("resolves a number or string value from a numeric client id without a fetch", function (assert) {
      for (const value of [2, "2"]) {
        const engine = new SelectEngine({
          options: [
            { id: 1, name: "Apple" },
            { id: 2, name: "Banana" },
          ],
        });
        assert.strictEqual(
          engine.resolveSelection(value)?.name,
          "Banana",
          `${typeof value} value: a client source resolves the numeric-id item`
        );
      }
    });
  });

  module("value equality (normalizeKey)", function () {
    const lowercase = (key) => key.toLowerCase();

    test("ids differing only in case are different options by default", function (assert) {
      const { engine } = controlledEngine({
        multiple: true,
        value: ["sam", "Sam"],
      });
      assert.deepEqual([...engine.value], ["sam", "Sam"], "both are held");
      assert.false(
        controlledEngine({ value: "sam" }).engine.isSelected({ id: "Sam" }),
        "a held id selects only its exact spelling"
      );
    });

    test("a pasted value matches its option through the normalized key", function (assert) {
      const engine = new SelectEngine({
        multiple: true,
        normalizeKey: (key) => key.replace(/^#/, "").toLowerCase(),
        options: [
          { id: "UI-Kit", name: "Interface" },
          { id: "core", name: "Core" },
        ],
      });

      assert.deepEqual(
        engine.parsePaste("#UI-KIT | core")?.map((option) => option.record.id),
        ["UI-Kit", "core"],
        "a value pasted in another case is the same option"
      );
    });

    test("ids with the same normalized key are the same option, also when a change is announced", function (assert) {
      const { engine } = controlledEngine({
        value: "sam",
        normalizeKey: lowercase,
      });
      assert.deepEqual(
        { ...engine.diffValues(["sam"], ["Sam", "ann"]) },
        { added: "ann", removed: undefined },
        "a respelled held id is neither added nor removed"
      );
      assert.true(
        engine.isSelected({ id: "Sam" }),
        "a row spelled differently is the held option"
      );
      assert.false(
        engine.isSelected({ id: "sammy" }),
        "a different id still is not selected"
      );
    });

    test("receives the string form of every id", function (assert) {
      const keys = [];
      const { engine } = controlledEngine({
        value: 5,
        normalizeKey: (key) => {
          keys.push(key);
          return key;
        },
      });
      assert.true(
        engine.isSelected({ id: "5" }),
        "numeric and string ids still match"
      );
      assert.true(keys.length > 0, "the normalizer is used");
      assert.true(
        keys.every((key) => typeof key === "string"),
        "the normalizer only sees strings"
      );
    });

    test("deselects a held id through a row spelled differently", function (assert) {
      const { engine, changes } = controlledEngine({
        multiple: true,
        normalizeKey: lowercase,
        value: ["sam", "bob"],
      });
      engine.toggle({ id: "Sam" });
      assert.deepEqual(
        changes.at(-1)[0],
        ["bob"],
        "toggling the row removes the held spelling instead of adding a second one"
      );
    });

    test("collapses held ids with the same key, keeping the first spelling", function (assert) {
      const { engine } = controlledEngine({
        multiple: true,
        normalizeKey: lowercase,
        value: ["Sam", "sam", "bob", "SAM"],
      });
      assert.deepEqual([...engine.value], ["Sam", "bob"]);
    });

    test("emits a picked item's own spelling", function (assert) {
      const { engine, changes } = controlledEngine({
        multiple: true,
        normalizeKey: lowercase,
        value: ["bob"],
      });
      engine.select({ id: "Sam" });
      assert.deepEqual(changes.at(-1)[0], ["bob", "Sam"]);
    });

    test("resolves a held id from an item spelled differently", function (assert) {
      const engine = new SelectEngine({
        options: [{ id: "Sam", name: "Sam Smith" }],
        normalizeKey: lowercase,
      });
      assert.strictEqual(engine.resolveSelection("sam")?.name, "Sam Smith");
    });
  });
});
// aria-setsize counts the whole set: the declared total, or the rows loaded so far.
module("Unit | ui-kit | select | SelectEngine | setSize", function (hooks) {
  setupTest(hooks);

  function rows(count) {
    return Array.from({ length: count }, (_, i) => ({
      id: i + 1,
      name: `Item ${i + 1}`,
    }));
  }

  test("each source shape sizes the set by what it knows", async function (assert) {
    for (const { name, args, loaded, total } of [
      {
        name: "a partially-loaded server source with a declared total",
        args: { load: () => ({ options: rows(10), total: 900 }) },
        loaded: 10,
        total: 900,
      },
      {
        name: "a complete server source",
        args: { load: () => ({ options: rows(10), hasMore: false }) },
        loaded: 10,
        total: 10,
      },
      {
        name: "a client source",
        args: { options: rows(300) },
        loaded: 300,
        total: 300,
      },
    ]) {
      const engine = new SelectEngine(args);

      const options = await engine.loadOptions(engine.loadContext);
      const [first] = engine.buildRows(options);

      assert.strictEqual(
        options.length,
        loaded,
        `${name}: every loaded row renders, with no engine-side render window`
      );
      assert.strictEqual(
        engine.total,
        total,
        `${name}: the total is exposed for the result-count announcement`
      );
      assert.strictEqual(
        first.setSize,
        total,
        `${name}: the known total sizes the set, even while a tail loads`
      );
      assert.strictEqual(
        first.posInSet,
        1,
        `${name}: each loaded row carries its own position from the start`
      );
    }
  });
});
/**
 * A paged source that records the filters it was asked for, so a test can prove a query was
 * genuinely re-fetched rather than served from a stale buffer.
 */
function recordingLoad(rowsFor) {
  const filters = [];
  const load = (filter) => {
    filters.push(filter);
    return Promise.resolve({ options: rowsFor(filter), hasMore: false });
  };
  return { load, filters };
}
const rowsFor = (filter) =>
  filter ? [{ id: `${filter}-a`, name: `${filter} result` }] : [];
module("Unit | ui-kit | select | SelectEngine | refiltering", function (hooks) {
  setupTest(hooks);

  test("re-fetches each already-loaded filter across several deletions in a row", async function (assert) {
    const { load, filters } = recordingLoad(rowsFor);
    const engine = new SelectEngine({ load });

    for (const filter of ["1", "12", "123"]) {
      engine.setFilter(filter);
      await engine.loadOptions(engine.loadContext);
    }

    assert.deepEqual(
      filters,
      ["1", "12", "123"],
      "typing forward fetches each new query"
    );

    // Backspace: back to filters whose keys were already settled.
    for (const filter of ["12", "1"]) {
      engine.setFilter(filter);
      const items = await engine.loadOptions(engine.loadContext);

      assert.deepEqual(
        recordsOf(items).map((item) => item.id),
        [`${filter}-a`],
        `after deleting back to "${filter}" the rows match the query`
      );
    }

    assert.deepEqual(
      filters,
      ["1", "12", "123", "12", "1"],
      "every deletion re-fetched instead of reusing a settled key"
    );
  });
});
module("Unit | ui-kit | select | SelectEngine | selectMany", function (hooks) {
  setupTest(hooks);

  const A = { id: 1, name: "A" };
  const B = { id: 2, name: "B" };
  const C = { id: 3, name: "C" };

  test("batch skips disabled and action options, caches new records and runs middleware once", function (assert) {
    const middleware = sinon.spy((next) => next());
    extendSelects((selects) =>
      selects.forAll((spec) => spec.change(middleware))
    );
    const action = sinon.spy();
    const onSelect = sinon.spy();
    const { engine, changes } = controlledEngine({
      multiple: true,
      value: ["1"],
      maximum: 3,
      onSelect,
    });
    engine.control.selectMany([
      A,
      selectOption(B, { disabled: true }),
      selectOption(B, { onSelect: action }),
      B,
      { ...B, id: "2" },
      C,
      { id: 4 },
    ]);
    assert.deepEqual(
      changes.map(([value, items]) => [value, items]),
      [
        [
          [1, 2, 3],
          [A, B, C],
        ],
      ],
      "one batch with only eligible items, the re-picked held value taking its record's type"
    );
    assert.deepEqual(
      onSelect.args.map(([values]) => values),
      [[1, 2, 3]],
      "one pick report, with the held value re-picked and each key once"
    );
    assert.strictEqual(middleware.callCount, 1, "one middleware invocation");
    assert.strictEqual(action.callCount, 0, "action options are skipped");

    engine.control.selectMany([A, C]);
    assert.strictEqual(changes.length, 1, "an all-held batch changes nothing");
    assert.deepEqual(
      onSelect.lastCall.args[0],
      [1, 3],
      "an all-held batch is still reported as picked"
    );
    assert.strictEqual(engine.resolveSingleSync(2), B, "new items are cached");
    assert.strictEqual(
      engine.resolveSingleSync(3),
      C,
      "every new item is cached"
    );
  });

  test("single select chooses the first new eligible item", function (assert) {
    const { engine, changes } = controlledEngine({ value: 1 });
    engine.selectMany([A, selectOption(B, { disabled: true }), C, B]);
    assert.deepEqual(
      changes.map(([value, items]) => [value, items]),
      [[3, C]],
      "single select emits its first new item only"
    );
  });

  test("locked batches and empty batches emit nothing", function (assert) {
    const { engine, changes } = controlledEngine({
      multiple: true,
      locked: () => true,
    });
    engine.selectMany([A, B]);
    assert.strictEqual(changes.length, 0, "locked batches do not emit");
    const empty = controlledEngine({ multiple: true });
    empty.engine.selectMany([]);
    assert.strictEqual(empty.changes.length, 0, "empty batches do not emit");
  });

  test("fully capped batches supersede pending work before truncation", async function (assert) {
    const { engine, changes } = controlledEngine({
      multiple: true,
      value: [1],
      maximum: 1,
    });
    const gate = deferred();
    let scope;
    const done = engine.control.update(async (current) => {
      scope = current;
      await gate.promise;
      current.clear();
    });
    try {
      engine.control.selectMany([B, C]);
      assert.false(
        scope.current,
        "even a capped batch revokes the older scope"
      );
    } finally {
      gate.resolve();
      await done;
    }
    assert.strictEqual(changes.length, 0, "the old clear cannot land");
  });
});
module(
  "Unit | ui-kit | select | SelectEngine | maxLoaded and cursor",
  function (hooks) {
    setupTest(hooks);

    const A = { id: 1, name: "One" };
    const B = { id: 2, name: "Two" };
    const C = { id: 3, name: "Three" };

    test("a changed cap shows more or fewer of the loaded rows without asking again", async function (assert) {
      let maxLoaded = 3;
      let loads = 0;
      const engine = new SelectEngine({
        get maxLoaded() {
          return maxLoaded;
        },
        load: () => {
          loads++;
          return { options: [A, B, C, { id: 4, name: "Four" }] };
        },
      });
      const shown = (loaded) => engine.listInputs(loaded, engine.filter);

      const loaded = await engine.loadOptions(engine.loadContext);
      assert.deepEqual(
        shown(loaded).map((option) => option.record),
        [A, B, C],
        "the cap cuts the list"
      );
      assert.true(engine.atCapWithMore, "the rows it hides produce the hint");

      maxLoaded = undefined;
      engine.reloadIfContextChanged();
      assert.strictEqual(
        shown(await engine.loadOptions(engine.loadContext)).length,
        4,
        "removing the cap shows the rows it hid"
      );
      assert.false(engine.atCapWithMore, "the uncapped list has no hint");

      maxLoaded = 2;
      engine.reloadIfContextChanged();
      assert.strictEqual(
        shown(await engine.loadOptions(engine.loadContext)).length,
        2,
        "a lowered cap hides them again"
      );
      assert.true(engine.atCapWithMore, "and brings the hint back");
      assert.strictEqual(loads, 1, "no change of cap asked the loader again");
    });

    test("a cap is read as a whole number of rows and must be at least one", async function (assert) {
      let maxLoaded;
      const engine = new SelectEngine({
        get maxLoaded() {
          return maxLoaded;
        },
        load: () => ({ options: [A, B, C] }),
      });
      const loaded = await engine.loadOptions(engine.loadContext);
      const shownCount = () => engine.listInputs(loaded, engine.filter).length;

      for (const [cap, count] of [
        [undefined, 3],
        [2.9, 2],
        [1, 1],
        [Infinity, 3],
      ]) {
        maxLoaded = cap;
        assert.strictEqual(shownCount(), count, `${cap} shows ${count}`);
        assert.strictEqual(
          engine.loadedCount,
          count,
          `${cap} reports ${count} shown`
        );
      }

      for (const cap of [0, -1, 0.5, NaN]) {
        maxLoaded = cap;
        assert.throws(shownCount, /@maxLoaded/, `${cap} is refused`);
      }
    });

    test("an uncapped source remains revealable after each page settles", async function (assert) {
      const engine = new SelectEngine({
        load: (_query, { offset = 0 }) => ({
          options: Array.from({ length: 60 }, (_, index) => ({
            id: offset + index,
            name: `Item ${offset + index}`,
          })),
          hasMore: true,
        }),
      });
      for (let index = 0; index < 6; index++) {
        await engine.loadOptions(engine.loadContext);
        assert.true(
          engine.canRevealMore,
          "the settled source still has more rows"
        );
        assert.true(engine.revealMore(), "the next page is requested");
        assert.true(engine.serverPending, "the next page is now pending");
        assert.false(engine.canRevealMore, "pending work gates another reveal");
      }
      assert.strictEqual(
        engine.loadedCount,
        360,
        "all six pages remain loaded"
      );
    });

    test("reset forgets the seen keys even when the next query returns the same ids", async function (assert) {
      const engine = new SelectEngine({
        load: (query) => [{ id: 1, name: query || "Initial" }],
      });
      await engine.loadOptions(engine.loadContext);
      engine.setFilter("Changed");
      let rows = await engine.loadOptions(engine.loadContext);
      assert.deepEqual(
        recordsOf(rows),
        [{ id: 1, name: "Changed" }],
        "a new query retains its own row"
      );
      engine.reload();
      rows = await engine.loadOptions(engine.loadContext);
      assert.deepEqual(
        recordsOf(rows),
        [{ id: 1, name: "Changed" }],
        "reload also clears held keys"
      );
    });

    test("a superseded response cannot replace the current query's opaque cursor", async function (assert) {
      const gate = deferred();
      const cursor = { after: [1, "opaque"] };
      const cursors = [];
      const engine = new SelectEngine({
        load: (query, opts) => {
          cursors.push(opts.cursor);
          return query ? { options: [B], hasMore: true, cursor } : gate.promise;
        },
      });
      const stale = engine.loadOptions(engine.loadContext);
      await Promise.resolve();
      engine.setFilter("current");
      await engine.loadOptions(engine.loadContext);
      gate.resolve({ options: [A], hasMore: true, cursor: "stale" });
      await stale;
      engine.revealMore();
      await engine.loadOptions(engine.loadContext);
      assert.strictEqual(
        cursors.at(-1),
        cursor,
        "the current cursor keeps its identity"
      );
    });

    test("a superseded response never replaces the record a value resolves to", async function (assert) {
      const gate = deferred();
      const engine = new SelectEngine({
        load: (query) => (query ? [B] : gate.promise),
      });
      const stale = engine.loadOptions(engine.loadContext);
      await Promise.resolve();
      engine.setFilter("current");
      await engine.loadOptions(engine.loadContext);
      gate.resolve([{ id: 2, name: "Stale two" }]);
      await stale;
      assert.strictEqual(
        engine.resolveSelection(2),
        B,
        "the value keeps the record the current query sent"
      );
    });
  }
);
module(
  "Unit | ui-kit | select | SelectEngine | held value reads",
  function (hooks) {
    setupTest(hooks);

    function rows(count) {
      return Array.from({ length: count }, (_, index) => ({
        id: index + 1,
        name: `Item ${index + 1}`,
      }));
    }

    function countingValue(ids) {
      const counter = { reads: 0 };
      const value = new Proxy(ids, {
        get(target, property, receiver) {
          if (typeof property === "string" && /^\d+$/.test(property)) {
            counter.reads++;
          }
          return Reflect.get(target, property, receiver);
        },
      });
      return { counter, value };
    }

    test("a rebuild reads the held values a fixed number of times, not once per row", function (assert) {
      const items = rows(1000);
      const { counter, value } = countingValue(
        items.slice(0, 50).map((i) => i.id)
      );
      const engine = new SelectEngine({
        options: items,
        multiple: true,
        get value() {
          return value;
        },
      });

      counter.reads = 0;
      const descriptors = engine.buildRows(
        engine.loadOptions(engine.loadContext)
      );

      assert.strictEqual(
        descriptors.filter((descriptor) => descriptor.flags.selected).length,
        50,
        "every held row is marked selected"
      );
      assert.true(
        counter.reads <= 150,
        `1000 rows with 50 held read the value ${counter.reads} times; a per-row copy reads it at least 50000 times`
      );
    });

    test("an in-place change to a tracked value updates selection", function (assert) {
      const items = rows(5);
      const value = trackedArray([1]);
      const engine = new SelectEngine({
        options: items,
        multiple: true,
        get value() {
          return value;
        },
      });

      assert.true(engine.isSelected(items[0]), "the held row reads selected");
      assert.false(engine.isSelected(items[1]), "another row does not");

      value.push(2);

      assert.true(
        engine.isSelected(items[1]),
        "a row pushed onto the held array reads selected"
      );
    });

    test("a new value array replaces the held set", function (assert) {
      const items = rows(5);
      const state = trackedObject({ value: [1, 2] });
      const engine = new SelectEngine({
        options: items,
        multiple: true,
        get value() {
          return state.value;
        },
      });

      assert.true(engine.isSelected(items[1]), "row 2 starts selected");

      state.value = [3];

      assert.false(engine.isSelected(items[1]), "row 2 is no longer held");
      assert.true(engine.isSelected(items[2]), "row 3 now is");
      assert.deepEqual(
        [...engine.value],
        [3],
        "the value reflects the new array"
      );
    });
  }
);
module(
  "Unit | ui-kit | select | SelectEngine | locked values",
  function (hooks) {
    setupTest(hooks);

    const A = { id: 1, name: "One" };
    const B = { id: 2, name: "Two" };
    const C = { id: 3, name: "Three" };
    const D = { id: 4, name: "Four" };

    test("refuses removing a held locked value through every removal path", function (assert) {
      for (const [name, value, remove] of [
        ["deselect", [A.id, B.id], (engine) => engine.deselect(A)],
        ["toggle", [A.id, B.id], (engine) => engine.toggle(A)],
        ["activate", [A.id, B.id], (engine) => engine.activate(A)],
        [
          "EngineControl deselect",
          [A.id, B.id],
          (engine) => engine.control.deselect(A),
        ],
        // The locked value is last, so deselectLast must stop rather than skip to B.
        ["deselectLast", [B.id, A.id], (engine) => engine.deselectLast()],
      ]) {
        const { engine, changes } = controlledEngine({
          multiple: true,
          options: [A, B],
          value,
          lockedValues: [A.id],
        });

        remove(engine);

        assert.deepEqual(
          changes,
          [],
          `${name}: the refused removal emits nothing`
        );
        assert.deepEqual(
          engine.value,
          value,
          `${name}: every held value remains`
        );
      }
    });

    test("permits removing an unlocked value through deselect and deselectLast", function (assert) {
      for (const [name, remove] of [
        ["deselect", (engine) => engine.deselect(B)],
        ["deselectLast", (engine) => engine.deselectLast()],
      ]) {
        const lockedValues = [A.id];
        const { engine, changes } = controlledEngine({
          multiple: true,
          options: [A, B],
          value: [...lockedValues, B.id],
          lockedValues,
        });

        remove(engine);

        assert.deepEqual(
          changes.map(([value, items]) => [value, items]),
          [[lockedValues, [A]]],
          `${name}: one change removes only the unlocked item and resolves the retained item`
        );
      }
    });

    test("clear retains every locked key in held order with reason clear", function (assert) {
      const value = [C.id, B.id, A.id, D.id];
      const lockedValues = [A.id, C.id];
      const retained = value.filter((id) => lockedValues.includes(id));
      const { engine, changes } = controlledEngine({
        multiple: true,
        options: [A, B, D],
        value,
        lockedValues,
      });

      engine.clear();

      assert.deepEqual(
        changes.map(([next, items, change]) => [next, items, change.reason]),
        [[retained, [A], "clear"]],
        "clear preserves even an unresolved locked id, held order, and clear metadata"
      );
    });

    test("clear emits nothing when every held value is locked", function (assert) {
      const value = [B.id, A.id];
      const { engine, changes } = controlledEngine({
        multiple: true,
        options: [A, B],
        value,
        lockedValues: [...value].reverse(),
      });

      engine.clear();

      assert.deepEqual(
        changes,
        [],
        "clearing only locked values emits nothing"
      );
    });

    test("programmatic clears through an action option or an update scope retain locked values", async function (assert) {
      for (const [name, clear] of [
        [
          "an action option's EngineControl",
          (engine) =>
            engine.activate(
              selectOption(
                { id: "clear-action" },
                { onSelect: (_record, control) => control.clear() }
              )
            ),
        ],
        [
          "an update scope",
          (engine) => engine.control.update((scope) => scope.clear()),
        ],
      ]) {
        const lockedValues = [A.id];
        const { engine, changes } = controlledEngine({
          multiple: true,
          options: [A, B],
          value: [...lockedValues, B.id],
          lockedValues,
        });

        await clear(engine);

        assert.deepEqual(
          changes.map(([value, items, change]) => [
            value,
            items,
            change.reason,
          ]),
          [[lockedValues, [A], "clear"]],
          `${name}: the programmatic clear cannot drop a locked key`
        );
      }
    });

    test("protects deselect through an extension's EngineControl", function (assert) {
      let attempted = false;
      extendSelects((selects) =>
        selects.forAll((spec) =>
          spec.change((next, { control }) => {
            if (!attempted) {
              attempted = true;
              control.deselect(A);
            }
            next();
          })
        )
      );
      const value = [A.id, B.id];
      const { engine, changes } = controlledEngine({
        multiple: true,
        options: [A, B, C],
        value,
        lockedValues: [A.id],
      });

      engine.select(C);

      assert.true(attempted, "the extension attempted the locked removal");
      assert.deepEqual(
        changes.map(([next, items]) => [next, items]),
        [
          [
            [...value, C.id],
            [A, B, C],
          ],
        ],
        "only the original addition commits"
      );
    });

    test("refuses scope deselect without revoking the scope's later addition", async function (assert) {
      const value = [A.id, B.id];
      const { engine, changes } = controlledEngine({
        multiple: true,
        options: [A, B, C],
        value,
        lockedValues: [A.id],
      });

      await engine.update(async (scope) => {
        await Promise.resolve();
        scope.deselect(A);
        assert.true(
          scope.current,
          "a refused own write keeps update authority"
        );
        scope.select(C);
      });

      assert.deepEqual(
        changes.map(([next, items]) => [next, items]),
        [
          [
            [...value, C.id],
            [A, B, C],
          ],
        ],
        "the scope adds alongside the locked value without emitting a removal"
      );
    });

    test("protects a locked key held in another form", function (assert) {
      const staff = { id: "staff", name: "Staff" };
      for (const { name, args, target } of [
        {
          name: "a numeric lock on a string-held key",
          args: {
            options: [B, C],
            value: [String(C.id), B.id],
            lockedValues: [C.id],
          },
          target: C,
        },
        {
          name: "a differently cased lock under normalizeKey",
          args: {
            options: [staff, B],
            value: [staff.id, B.id],
            lockedValues: ["Staff"],
            normalizeKey: (key) => key.toLowerCase(),
          },
          target: staff,
        },
      ]) {
        const { engine, changes } = controlledEngine({
          multiple: true,
          ...args,
        });

        engine.deselect(target);

        assert.deepEqual(changes, [], `${name}: the removal is refused`);
        assert.deepEqual(
          engine.value,
          args.value,
          `${name}: the key stays held in its own form`
        );
      }
    });

    test("permits additions whose emitted ids retain normalized locked keys", function (assert) {
      const staff = { id: "STAFF", name: "Staff" };
      const held = "staff";
      const { engine, changes } = controlledEngine({
        multiple: true,
        options: [staff, B],
        value: [held],
        lockedValues: ["Staff"],
        normalizeKey: (key) => key.toLowerCase(),
      });

      engine.select(B);

      assert.deepEqual(
        changes.map(([value, items]) => [value, items]),
        [
          [
            [staff.id, B.id],
            [staff, B],
          ],
        ],
        "native item ids may be emitted when the normalized locked key survives"
      );
    });

    for (const [name, act] of Object.entries({
      deselect: (engine) => engine.deselect(A),
      toggle: (engine) => engine.toggle(A),
      activate: (engine) => engine.activate(A),
      deselectLast: (engine) => engine.deselectLast(),
      clear: (engine) => engine.clear(),
      "EngineControl deselect": (engine) => engine.control.deselect(A),
      "EngineControl clear": (engine) => engine.control.clear(),
    })) {
      test(`refused ${name} supersedes an in-flight update at once`, async function (assert) {
        const { engine, changes } = controlledEngine({
          multiple: true,
          options: [A, B],
          value: [A.id],
          lockedValues: [A.id],
        });
        const gate = deferred();
        let seen;
        const done = engine.control.update(async (scope) => {
          seen = scope;
          await gate.promise;
          scope.select(B);
        });

        try {
          assert.true(engine.control.pending, "the update starts pending");
          act(engine);

          assert.false(
            seen.current,
            "the refused intent revokes update authority"
          );
          assert.false(
            engine.control.pending,
            "the refused intent ends pending state"
          );
          assert.true(
            seen.signal.aborted,
            "the refused intent aborts the update"
          );
          assert.deepEqual(changes, [], "the refused intent emits nothing");
        } finally {
          gate.resolve();
          await done;
        }

        assert.deepEqual(changes, [], "the superseded update cannot add later");
      });
    }

    test("counts held locked values toward maximum for select and selectMany", function (assert) {
      const value = [A.id, B.id];
      const maximum = value.length + 1;
      const { engine, changes } = controlledEngine({
        multiple: true,
        options: [A, B, C, D],
        value,
        lockedValues: [...value],
        maximum,
      });

      assert.strictEqual(
        engine.selectedCount,
        value.length,
        "locked values count as held"
      );
      assert.strictEqual(
        engine.remaining,
        maximum - value.length,
        "only one slot remains"
      );
      engine.selectMany([C, D]);
      engine.select(D);

      assert.deepEqual(
        changes.map(([next, items]) => [next, items]),
        [
          [
            [...value, C.id],
            [A, B, C],
          ],
        ],
        "the batch fills the remaining slot and the later select cannot exceed maximum"
      );
      assert.true(
        engine.atMaximum,
        "the locked and unlocked values together fill the cap"
      );
    });

    test("reads a newly added live lock on the next action without a value change", function (assert) {
      const value = [A.id, B.id];
      const locks = trackedObject({ value: [B.id] });
      const { engine, changes } = controlledEngine({
        multiple: true,
        options: [A, B, C],
        value,
        get lockedValues() {
          return locks.value;
        },
      });

      engine.deselect(B);
      assert.deepEqual(
        changes,
        [],
        "reading the initial lock does not change the held value"
      );
      locks.value = [...value];
      engine.deselect(A);

      assert.deepEqual(changes, [], "the next action honors the new lock");
      assert.deepEqual(
        engine.value,
        value,
        "the held value was never replaced"
      );
    });

    test("reads a removed live lock on the next action without a value change", function (assert) {
      const locks = trackedObject({ value: [A.id] });
      const { engine, changes } = controlledEngine({
        multiple: true,
        options: [A, B],
        value: [A.id, B.id],
        get lockedValues() {
          return locks.value;
        },
      });

      engine.deselect(A);
      assert.deepEqual(changes, [], "the initial live lock refuses removal");
      locks.value = [];
      engine.deselect(A);

      assert.deepEqual(
        changes.map(([value, items]) => [value, items]),
        [[[B.id], [B]]],
        "an emptied live lock permits removal"
      );
    });

    test("invalid lockedValues assert by the first public lock read", function (assert) {
      for (const { name, args, read } of [
        {
          name: "a non-array pipe string",
          args: {
            multiple: true,
            options: [A, B],
            value: [A.id, B.id],
            lockedValues: [A.id, B.id].join("|"),
          },
          read: A.id,
        },
        {
          name: "a nonempty locked set on a single select",
          args: {
            multiple: false,
            options: [A],
            value: A.id,
            lockedValues: [A.id],
          },
          read: A.id,
        },
        {
          name: "an undefined locked value that is not held",
          args: {
            multiple: true,
            options: [A],
            value: [A.id],
            lockedValues: [undefined],
          },
          read: A.id,
        },
        {
          name: "a locked key that is not held",
          args: {
            multiple: true,
            options: [A, B],
            value: [A.id],
            lockedValues: [B.id],
          },
          read: B.id,
        },
      ]) {
        assert.throws(
          () => {
            const { engine } = controlledEngine(args);
            engine.isLockedValue(read);
          },
          /Assertion Failed:/,
          `${name} asserts`
        );
      }
    });

    test("revalidates the subset when the parent changes only the held value", function (assert) {
      const value = [A.id];
      const { engine, setValue } = controlledEngine({
        multiple: true,
        options: [A, B],
        value,
        lockedValues: value,
      });

      assert.true(engine.isLockedValue(A.id), "the initial subset is valid");
      setValue([B.id]);

      assert.throws(
        () => engine.isLockedValue(A.id),
        /Assertion Failed:/,
        "the next lock read detects that the formerly locked key is no longer held"
      );
    });

    test("isLockedValue distinguishes held locked, held unlocked, and unheld keys", function (assert) {
      const unresolved = "unresolved";
      const { engine } = controlledEngine({
        multiple: true,
        options: [A, B, C],
        value: [A.id, B.id, unresolved],
        lockedValues: [A.id, unresolved],
      });

      assert.true(engine.isLockedValue(A.id), "a held locked key is locked");
      assert.false(
        engine.isLockedValue(B.id),
        "a held unlocked key is not locked"
      );
      assert.false(engine.isLockedValue(C.id), "an unheld key is not locked");
      assert.true(
        engine.isLockedValue(unresolved),
        "resolution is not required for a lock"
      );
    });

    test("isLockedValue uses string and normalized key matching", function (assert) {
      const held = [String(C.id), "staff"];
      const lockedValues = [C.id, "Staff"];
      const { engine } = controlledEngine({
        multiple: true,
        value: held,
        lockedValues,
        normalizeKey: (key) => key.toLowerCase(),
      });

      for (const value of [...held, ...lockedValues, "STAFF"]) {
        assert.true(
          engine.isLockedValue(value),
          `${value} denotes a held locked key`
        );
      }
      assert.false(
        engine.isLockedValue("staff-extra"),
        "normalization does not match a different key"
      );
    });
  }
);

module(
  "Unit | ui-kit | select | SelectEngine | multi limit state",
  function (hooks) {
    setupTest(hooks);

    test("the public limit getters reflect the live multi-select count", function (assert) {
      const state = trackedObject({ value: [1] });
      const engine = new SelectEngine({
        multiple: true,
        maximum: 3,
        minimum: 2,
        get value() {
          return state.value;
        },
      });

      assert.strictEqual(
        engine.maximum,
        3,
        "maximum exposes the configured cap"
      );
      assert.strictEqual(
        engine.minimum,
        2,
        "minimum exposes the configured floor"
      );
      assert.false(
        engine.atMaximum,
        "one of three selections is not at maximum"
      );
      assert.true(
        engine.belowMinimum,
        "one selection is below the minimum of two"
      );
      assert.strictEqual(engine.remaining, 2, "two cap slots remain");

      state.value = [1, 2, 3, 4];
      assert.true(
        engine.atMaximum,
        "an over-maximum value is still at maximum"
      );
      assert.false(
        engine.belowMinimum,
        "an over-maximum value is not below minimum"
      );
      assert.strictEqual(
        engine.remaining,
        0,
        "remaining is floored at zero above the cap"
      );
    });

    test("remaining counts null entries and is undefined when uncapped", function (assert) {
      const limited = new SelectEngine({
        multiple: true,
        maximum: 2,
        value: [null, 1],
      });
      const uncapped = new SelectEngine({
        multiple: true,
        value: [1],
      });

      // A null entry still resolves to a displayed, removable chip, so it occupies a slot like
      // any other held value — otherwise the visible selection could outgrow the cap.
      assert.strictEqual(
        limited.remaining,
        0,
        "null consumes one of the limited engine's cap slots"
      );
      assert.true(
        limited.atMaximum,
        "a null alongside a real value reaches the cap"
      );
      assert.strictEqual(
        uncapped.remaining,
        undefined,
        "remaining is undefined without a positive maximum"
      );
    });
  }
);

function clientItems(count) {
  return Array.from({ length: count }, (_, i) => ({
    id: i + 1,
    name: `Item ${i + 1}`,
  }));
}

module(
  "Unit | ui-kit | select | SelectEngine | held value edits and limits",
  function (hooks) {
    setupTest(hooks);

    test("unchanged held values have bounded reads across rebuilds and public reads", function (assert) {
      const items = clientItems(1000);
      let reads = 0;
      const counted = (ids) =>
        new Proxy(ids, {
          get(target, property, receiver) {
            if (typeof property === "string" && /^\d+$/.test(property)) {
              reads++;
            }
            return Reflect.get(target, property, receiver);
          },
        });
      const state = trackedObject({
        value: counted(items.slice(0, 50).map((item) => item.id)),
      });
      const engine = new SelectEngine({
        options: items,
        multiple: true,
        get value() {
          return state.value;
        },
      });

      reads = 0;
      for (let rebuild = 0; rebuild < 5; rebuild++) {
        engine.setFilter(rebuild % 2 ? "Item" : "");
        engine.reload();
        const descriptors = engine.buildRows(
          engine.loadOptions(engine.loadContext)
        );
        assert.strictEqual(
          descriptors.filter((row) => row.flags.selected).length,
          50,
          "each rebuild marks every held option"
        );
        assert.strictEqual(
          engine.value.length,
          50,
          "the public value stays current"
        );
        assert.true(
          engine.isSelected(items[0]),
          "direct selection reads agree"
        );
      }
      assert.true(reads <= 100, `unchanged values cost ${reads} input reads`);

      reads = 0;
      state.value = counted([900, 901]);
      for (let rebuild = 0; rebuild < 5; rebuild++) {
        assert.deepEqual(
          engine
            .buildRows(items)
            .filter((row) => row.flags.selected)
            .map((row) => row.value),
          [900, 901],
          "replacement changes every subsequent rebuild"
        );
      }
      assert.true(reads <= 4, `the replacement costs ${reads} input reads`);
    });

    test("matching rows has bounded held-id conversions across rebuilds", function (assert) {
      const items = clientItems(1000);
      let conversions = 0;
      const value = items.slice(0, 50).map((item) => ({
        toString() {
          conversions++;
          return String(item.id);
        },
      }));
      const engine = new SelectEngine({
        options: items,
        multiple: true,
        get value() {
          return value;
        },
      });

      conversions = 0;
      for (let rebuild = 0; rebuild < 3; rebuild++) {
        assert.strictEqual(
          engine.buildRows(items).filter((row) => row.flags.selected).length,
          50,
          "object ids match rows by their string form"
        );
        assert.false(
          engine.isSelected(items[999]),
          "an unheld row stays unselected"
        );
      }
      assert.true(
        conversions <= 100,
        `matching unchanged held ids costs ${conversions} conversions`
      );
    });

    test("same-length tracked edits update hidden rows and emitted selections immediately", function (assert) {
      const items = clientItems(5);
      const value = trackedArray([1, 2]);
      const changes = [];
      const engine = new SelectEngine(
        {
          options: items,
          multiple: true,
          hideSelected: true,
          get value() {
            return value;
          },
        },
        { onChange: (next) => changes.push(next) }
      );
      const before = engine.value;
      assert.deepEqual(
        engine.buildRows(items).map((row) => row.value),
        [3, 4, 5],
        "held rows start hidden"
      );

      value.splice(0, 1, 3);
      assert.deepEqual(
        engine.buildRows(items).map((row) => row.value),
        [1, 4, 5],
        "a same-length splice changes the hidden set"
      );
      value[1] = 4;
      assert.false(
        engine.isSelected(items[1]),
        "index replacement releases the old id"
      );
      assert.true(
        engine.isSelected(items[3]),
        "index replacement holds the new id"
      );
      engine.select(items[4]);
      engine.deselect(items[2]);
      assert.deepEqual(
        changes,
        [[3, 4, 5], [4]],
        "actions use the current consumer value without assuming emitted changes were applied"
      );
      assert.deepEqual(
        before,
        [1, 2],
        "earlier public snapshots remain unchanged"
      );
      assert.true(
        Object.isFrozen(engine.value),
        "the current public snapshot is frozen"
      );
      value.length = 0;
      assert.false(
        engine.hasValue,
        "truncating the tracked collection clears the selection"
      );
      assert.deepEqual(
        engine.buildRows(items).map((row) => row.value),
        [1, 2, 3, 4, 5],
        "truncating releases every hidden row"
      );
    });

    test("tracked growth and replacement update limits before the next action", function (assert) {
      const items = clientItems(5);
      const state = trackedObject({ value: trackedArray([1]) });
      const changes = [];
      const engine = new SelectEngine(
        {
          options: items,
          multiple: true,
          maximum: 2,
          minimum: 2,
          get value() {
            return state.value;
          },
        },
        { onChange: (next) => changes.push(next) }
      );
      assert.true(
        engine.belowMinimum,
        "the initial value is below the minimum"
      );
      assert.strictEqual(engine.remaining, 1, "one slot starts available");
      state.value.push(2);
      assert.true(engine.atMaximum, "in-place growth reaches the cap");
      assert.false(engine.belowMinimum, "in-place growth reaches the minimum");
      engine.select(items[2]);
      assert.deepEqual(changes, [], "the cap rejects an immediate add");

      state.value = [4];
      assert.strictEqual(engine.remaining, 1, "replacement restores a slot");
      engine.select(items[2]);
      assert.deepEqual(
        changes,
        [[4, 3]],
        "the next add preserves the replacement"
      );
    });

    test("mode readers remain live while the held value stays unchanged", function (assert) {
      let multiple = true;
      const value = [2];
      const engine = new SelectEngine({
        options: clientItems(5),
        get multiple() {
          return multiple;
        },
        get value() {
          return value;
        },
      });
      assert.deepEqual(engine.value, [2], "multi mode starts with an array");
      multiple = false;
      assert.strictEqual(
        engine.value,
        2,
        "the live mode reader changes the public shape"
      );
      multiple = true;
      assert.deepEqual(
        engine.value,
        [2],
        "switching back restores the multi shape"
      );
    });

    test("normalization keeps first ids, nullish counting and mode changes reactive", function (assert) {
      const items = clientItems(5);
      const state = trackedObject({
        value: [1, "1", null, undefined, 0, "0"],
        multiple: true,
      });
      const engine = new SelectEngine({
        options: items,
        get multiple() {
          return state.multiple;
        },
        get value() {
          return state.value;
        },
        noneOption: true,
      });
      assert.deepEqual(
        engine.value,
        [1, null, 0],
        "equivalent ids retain their first occurrence, including nullish ids"
      );
      assert.true(Object.isFrozen(engine.value), "multi values are frozen");
      assert.false(
        engine.isSelected({ id: null }),
        "nullish ids never match an ordinary row"
      );

      state.value = [2];
      state.multiple = false;
      assert.strictEqual(engine.value, 2, "single mode exposes the id");
      assert.true(
        engine.isSelected(items[1]),
        "single mode matches the new id"
      );
      state.value = null;
      assert.strictEqual(
        engine.value,
        null,
        "an empty single selection is null"
      );
      assert.true(
        engine.isSelected(
          engine.buildRows([]).find((row) => row.option.none).option
        ),
        "the none option represents empty single selection"
      );
      assert.false(
        engine.isSelected({ __none: true, id: null }),
        "a record shaped like the none option is only a record"
      );
      state.multiple = true;
      assert.deepEqual(engine.value, [], "empty multi mode exposes an array");
      state.value = 0;
      assert.deepEqual(
        engine.value,
        [0],
        "a falsy scalar is retained in multi mode"
      );
      assert.true(
        engine.isSelected({ id: "0" }),
        "falsy ids still match by string form"
      );
    });
  }
);
