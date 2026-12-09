import { createCache, getValue } from "@glimmer/tracking/primitives/cache";
import { trackedArray, trackedObject } from "@ember/reactive/collections";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import {
  controlledEngine,
  customizeSelects,
} from "discourse/tests/helpers/ui-kit/select/select-customization-helpers";
import { mergeArgs } from "discourse/tests/helpers/ui-kit/select/select-engine-args";
import SelectEngine, {
  selectOption,
} from "discourse/ui-kit/select/select-engine";

/** Registers a `forAll` setup for every select created in the rest of the test. */
function customize(setup) {
  customizeSelects((selects) => selects.forAll(setup));
}
function deferred() {
  let resolve;
  const promise = new Promise((res) => {
    resolve = res;
  });
  return { promise, resolve };
}
function assertRecord(
  assert,
  engine,
  record,
  input = record,
  multiple = false
) {
  assert.strictEqual(
    engine.resolveSingleSync(record.id),
    record,
    "the synchronous lookup returns the key's record"
  );
  assert.strictEqual(
    multiple
      ? engine.resolveSelection([record.id])[0]
      : engine.resolveSelection(record.id),
    record,
    "selection resolves synchronously to the same record"
  );
  for (const kind of ["list", "held"]) {
    assert.strictEqual(
      engine.resolvedOptionFor(String(record.id), { kind, input })?.record,
      record,
      `the ${kind} resolved option shares the lookup's record`
    );
  }
}
module("Unit | ui-kit | select | SelectEngine | list view", function (hooks) {
  setupTest(hooks);

  for (const tier of ["valueRecords", "local", "extra", "sighting", "view"]) {
    test(`rows use the ${tier} record and the row input's presentation`, async function (assert) {
      const record = {
        id: "a",
        title: "Canonical",
        detail: "Canonical detail",
      };
      const copy = { ...record, title: "Copy", detail: "Copy detail" };
      const lower = { ...record, title: "Lower priority" };
      const input = selectOption(tier === "view" ? record : copy, {
        label: "Row label",
        description: "Row detail",
      });
      const engine = new SelectEngine(
        mergeArgs(
          {
            labelField: "title",
            descriptionField: "detail",
            get value() {
              return tier === "sighting" ? record.id : null;
            },
            options:
              tier === "local"
                ? [record]
                : tier === "valueRecords"
                  ? [lower]
                  : [],
          },
          tier === "valueRecords" && { valueRecords: [record] },
          ["valueRecords", "local", "extra"].includes(tier) && {
            extraOptions: ({ filter }) =>
              filter === "" ? [tier === "extra" ? record : lower] : [],
          },
          { resolveValue: () => record }
        )
      );
      if (tier === "sighting") {
        await engine.resolveSelection(record.id);
      }
      engine.setFilter("query");
      const [row] = engine.buildRows([input]);
      assert.strictEqual(
        row.record,
        record,
        "the row carries the key's one record"
      );
      assert.strictEqual(
        row.resolved?.record,
        record,
        "the resolved option carries that same record"
      );
      assert.strictEqual(
        row.resolved?.label,
        "Row label",
        "the input supplies an explicit label"
      );
      assert.strictEqual(
        row.resolved?.description,
        "Row detail",
        "the input supplies an explicit description"
      );
    });
  }

  test("native copies contribute changed presentation without replacing the record", function (assert) {
    const record = Object.freeze({
      id: "a",
      title: "Original",
      detail: "Original detail",
      group: "Original group",
    });
    customize((spec) =>
      spec.content((options) =>
        options.map((option) => ({
          ...option.record,
          title: "Content label",
          detail: "Content detail",
          group: "Copy group",
        }))
      )
    );
    const engine = new SelectEngine({
      options: [record],
      labelField: "title",
      descriptionField: "detail",
    });
    const [row] = engine.buildRows([record]);
    assert.strictEqual(
      row.record,
      record,
      "a content copy never becomes the record"
    );
    assert.strictEqual(
      row.resolved?.label,
      "Content label",
      "the changed label becomes explicit presentation"
    );
    assert.strictEqual(
      row.resolved?.description,
      "Content detail",
      "the changed description becomes explicit presentation"
    );
    assert.strictEqual(
      record.title,
      "Original",
      "the original stays untouched"
    );
  });

  test("extras override content and source presentation without claiming the local record", function (assert) {
    const record = { id: "a", name: "Local", detail: "Local detail" };
    customize((spec) =>
      spec.content((options) =>
        options.map((option) =>
          option.with({ label: "Content", description: "Content detail" })
        )
      )
    );
    const engine = new SelectEngine({
      options: [
        selectOption(record, { label: "Source", description: "Source detail" }),
      ],
      valueRecords: [
        selectOption(record, { label: "Held", description: "Held detail" }),
      ],
      extraOptions: () => [
        selectOption({ ...record, name: "Extra copy" }, { label: "Extra" }),
      ],
    });
    const rows = engine.buildRows(engine.loadOptions(engine.loadContext));
    assert.strictEqual(
      rows.length,
      1,
      "the duplicate extra owns one displayed slot"
    );
    assert.strictEqual(
      rows[0].record,
      record,
      "the local record outranks the extra copy"
    );
    assert.strictEqual(
      rows[0].resolved?.label,
      "Extra",
      "the extra's explicit label wins"
    );
    assert.strictEqual(
      rows[0].resolved?.description,
      "Content detail",
      "an absent extra property preserves the content contribution"
    );
  });

  test("data edges share the authoritative record behind a content copy", function (assert) {
    const listed = { id: "a", name: "Listed" };
    const authoritative = { ...listed, name: "Authoritative", rich: true };
    const state = trackedObject({ value: null });
    const onChange = sinon.spy((value) => (state.value = value));
    const middleware = sinon.spy((next) => next());
    const onReconfirm = sinon.spy();
    const allowCreate = sinon.spy(() => false);
    customize((spec) => {
      spec.content((options) =>
        options.map((option) => ({ ...option.record, name: "Copy" }))
      );
      spec.change(middleware);
    });
    const engine = new SelectEngine(
      {
        options: [listed],
        valueRecords: [authoritative],
        get value() {
          return state.value;
        },
        allowCreate,
        createOption: (name) => ({ id: name, name }),
      },
      { onChange, onReconfirm }
    );
    engine.setFilter("query");
    const [row] = engine.buildRows([listed]);
    engine.activate(row.option);
    engine.select(row.option, { programmatic: true });
    assert.strictEqual(
      onChange.firstCall?.args[1],
      authoritative,
      "onChange gets the authoritative record"
    );
    assert.strictEqual(
      middleware.firstCall?.args[1].records,
      authoritative,
      "middleware gets the same record"
    );
    assert.strictEqual(
      onReconfirm.firstCall?.args[0],
      authoritative,
      "reconfirm gets the same record"
    );
    assert.strictEqual(
      allowCreate.firstCall?.args[1][0],
      authoritative,
      "allowCreate maps the displayed membership to the same record"
    );
  });

  for (const paged of [false, true]) {
    test(`${paged ? "paged runs" : "local groups"} use authoritative group keys through copies`, async function (assert) {
      const records = [
        { id: "a", name: "A", group: "One" },
        { id: "b", name: "B", group: "Two" },
        { id: "c", name: "C", group: "One" },
      ];
      const opts = {
        ...(paged ? { load: () => records } : { options: records }),
        valueRecords: records,
        groupBy: "group",
        groupHeader: (key) => key,
      };
      const baseline = new SelectEngine(opts);
      const expected = baseline.buildRows(
        await baseline.loadOptions(baseline.loadContext)
      );
      customize((spec) =>
        spec.content((options) =>
          options.map((option) => ({ ...option.record, group: "Copy group" }))
        )
      );
      const groupBy = sinon.spy((record) => record.group);
      const engine = new SelectEngine(mergeArgs(opts, { groupBy }));
      const rows = engine.buildRows(
        await engine.loadOptions(engine.loadContext)
      );
      assert.deepEqual(
        rows.map((row) => row.key),
        expected.map((row) => row.key),
        "copies preserve group/run row keys and repeated runs"
      );
      assert.deepEqual(
        rows.filter((row) => row.group).map((row) => row.group.key),
        paged ? ["One", "Two", "One"] : ["One", "Two"],
        "boundaries keep the authoritative group keys"
      );
      assert.true(
        groupBy.args.every(([record]) => records.includes(record)),
        "groupBy gets only canonical records"
      );
    });
  }

  test("default filtering uses pre-content explicit labels and counts the filtered population", function (assert) {
    const inputs = [
      selectOption({ id: "alias", title: "Miss" }, { label: "Needle alias" }),
      { id: "field", title: "Needle field" },
      selectOption({ id: "empty", title: "Needle hidden" }, { label: "" }),
      selectOption({ id: "renamed", title: "Needle old" }, { label: "Miss" }),
    ];
    customize((spec) =>
      spec.content((options) => [
        ...options.map((option) => option.with({ label: "Content miss" })),
        selectOption(
          { id: "injected", title: "Not a match" },
          { label: "Injected" }
        ),
      ])
    );
    const engine = new SelectEngine({ options: inputs, labelField: "title" });
    engine.setFilter("NEEDLE");
    assert.deepEqual(
      engine.filteredOptions?.map((option) => option.record.id),
      ["alias", "field"],
      "source settings precede fields and empty suppresses matching"
    );
    assert.strictEqual(engine.total, 2, "total counts filtered local inputs");
    assert.strictEqual(
      engine.loadedCount,
      2,
      "loadedCount counts the same population"
    );
    const rows = engine.buildRows(engine.filteredOptions ?? []);
    assert.deepEqual(
      rows.map((row) => row.value),
      ["alias", "field", "injected"],
      "content renames and additions are never filtered again"
    );
  });

  test("explicit filterBy forms receive canonical records and ignore presentation", function (assert) {
    const local = [
      { id: "a", name: "Needle", keywords: "miss" },
      { id: "b", name: "Needle", keywords: "miss" },
    ];
    const records = local.map((record, index) => ({
      ...record,
      keywords: index ? "miss" : "needle",
      rich: true,
    }));
    const filterBy = sinon.spy((record, term) => record.keywords === term);
    for (const filter of [filterBy, "keywords"]) {
      const engine = new SelectEngine({
        options: local.map((record) =>
          selectOption(record, { label: "Wrong presentation" })
        ),
        valueRecords: records,
        filterBy: filter,
      });
      engine.setFilter("NEEDLE");
      assert.deepEqual(
        engine.filteredOptions?.map((option) => option.record.id),
        ["a"],
        "explicit filtering uses record data, independently of the label"
      );
      assert.strictEqual(
        engine.total,
        1,
        "the explicit predicate also determines total"
      );
      assert.strictEqual(
        engine.loadedCount,
        1,
        "loadedCount shares its population"
      );
    }
    assert.true(filterBy.called, "the predicate is called");
    assert.true(
      filterBy.args.every(
        ([record, term]) => records.includes(record) && term === "needle"
      ),
      "the predicate gets canonical records and the normalized query"
    );
  });

  test("paste matching uses resolved option labels from settings and authoritative fields", function (assert) {
    const local = [
      { id: "a", name: "Local A" },
      { id: "b", name: "Local B" },
      { id: "c", name: "Must not match" },
    ];
    const records = local.map((record) => ({
      ...record,
      name: `Canonical ${record.id}`,
    }));
    const engine = new SelectEngine({
      options: [
        selectOption(local[0], { label: "Alias" }),
        local[1],
        selectOption(local[2], { label: "" }),
      ],
      valueRecords: records,
      multiple: true,
    });
    const pasted = engine.parsePaste("ALIAS | canonical b | Must not match");
    assert.deepEqual(
      pasted?.map((input) => input.record.id),
      ["a", "b"],
      "matching follows explicit and derived resolved option labels, including empty suppression"
    );
    const state = trackedObject({ value: [] });
    const onChange = sinon.spy((value) => (state.value = value));
    const controlled = new SelectEngine(
      {
        options: local,
        valueRecords: records,
        multiple: true,
        get value() {
          return state.value;
        },
      },
      { onChange }
    );
    controlled.selectMany(pasted ?? []);
    assert.strictEqual(
      onChange.firstCall?.args[1][0],
      records[0],
      "the first matched input emits its canonical record"
    );
    assert.strictEqual(
      onChange.firstCall?.args[1][1],
      records[1],
      "the second matched input emits its canonical record"
    );
  });

  test("paste matching follows content and extra resolved option labels", function (assert) {
    const record = { id: "a", name: "Original" };
    const extra = { id: "b", name: "Extra record" };
    customize((spec) =>
      spec.content((options) =>
        options.map((option) => ({ ...option.record, name: "Content alias" }))
      )
    );
    const engine = new SelectEngine({
      options: [record],
      extraOptions: () => [selectOption(extra, { label: "Extra alias" })],
      multiple: true,
    });
    engine.buildRows(engine.loadOptions(engine.loadContext));
    assert.deepEqual(
      engine
        .parsePaste("CONTENT ALIAS | Extra alias")
        ?.map((input) => input.record.id),
      ["a", "b"],
      "paste matches the same content and extra presentation as the displayed resolved options"
    );
    assert.deepEqual(
      engine.parsePaste("Original | Extra record"),
      [],
      "superseded record labels no longer match"
    );
  });

  test("describeRecords carries records without reading presentation", function (assert) {
    const presentation = trackedObject({
      label: "Before",
      description: "Before detail",
    });
    let reads = 0;
    let runs = 0;
    const record = {
      id: "a",
      get name() {
        reads++;
        return presentation.label;
      },
      get detail() {
        reads++;
        return presentation.description;
      },
    };
    const engine = new SelectEngine({
      options: [record],
      descriptionField: "detail",
    });
    const cache = createCache(() => {
      runs++;
      return engine.describeRecords([record]);
    });
    const before = getValue(cache);
    assert.strictEqual(
      before[0].record,
      record,
      "the held descriptor retains the original record"
    );
    assert.strictEqual(
      reads,
      0,
      "describing held records reads no presentation"
    );
    presentation.label = "After";
    presentation.description = "After detail";
    assert.strictEqual(
      getValue(cache),
      before,
      "presentation never invalidates held async data"
    );
    assert.strictEqual(runs, 1, "held descriptors run only once");
  });

  for (const refusal of ["declined", "vetoed", "superseded"]) {
    test(`a ${refusal} pick cannot pin a later row's record or settings`, async function (assert) {
      const stale = { id: "a", name: "Stale pick" };
      const fresh = { id: "a", name: "Fresh view", detail: "Fresh detail" };
      const state = trackedObject({ value: null });
      const onChange = sinon.spy();
      if (refusal === "vetoed") {
        customize((spec) => spec.change(() => {}));
      }
      const engine = new SelectEngine(
        {
          options: [],
          get value() {
            return state.value;
          },
          descriptionField: "detail",
        },
        { onChange }
      );
      engine.select(
        selectOption(stale, {
          label: "Stale label",
          description: "Stale detail",
        })
      );
      if (refusal === "superseded") {
        engine.select({ id: "b", name: "Newer emit" });
        state.value = "a";
      }
      await Promise.resolve();
      const [row] = engine.buildRows([fresh]);
      assert.strictEqual(
        row.record,
        fresh,
        "an unaccepted pick cannot replace the row's record"
      );
      assert.strictEqual(
        row.resolved?.record,
        fresh,
        "the listed resolved option also forgets the stale pick"
      );
      assert.strictEqual(
        row.resolved?.label,
        "Fresh view",
        "the stale label never leaks"
      );
      assert.strictEqual(
        row.resolved?.description,
        "Fresh detail",
        "the stale description never leaks"
      );
      assert.strictEqual(
        onChange.callCount,
        refusal === "vetoed" ? 0 : refusal === "superseded" ? 2 : 1,
        "the intended refusal path was exercised"
      );
    });
  }

  for (const phase of ["before a build", "while filtered out"]) {
    test(`paste creation receives canonical records ${phase}`, function (assert) {
      const local = [
        { id: "a", name: "Apple" },
        { id: "b", name: "Banana" },
      ];
      const records = local.map((record) => ({ ...record, detail: "Full" }));
      const allowCreate = sinon.spy(() => false);
      const engine = new SelectEngine({
        multiple: true,
        options: local,
        valueRecords: records,
        allowCreate,
        createOption: (name) => ({ id: name, name }),
      });
      if (phase === "while filtered out") {
        engine.setFilter("no matching fruit");
        engine.buildRows(engine.filteredOptions ?? []);
        allowCreate.resetHistory();
      }

      const pasted = engine.parsePaste("Kiwi | Mango");

      assert.strictEqual(
        allowCreate.callCount,
        2,
        "both unknown names reach the creation callback"
      );
      for (const [name, candidates] of allowCreate.args) {
        for (const [index, record] of records.entries()) {
          assert.strictEqual(
            candidates[index],
            record,
            `${name} creation receives the canonical ${record.id} record ${phase}`
          );
        }
        assert.strictEqual(
          candidates.length,
          records.length,
          "paste creation sees all current source candidates"
        );
      }
      assert.deepEqual(
        pasted,
        [],
        "declined names produce no paste selections"
      );
    });
  }

  for (const presentation of ["record label", "explicit label"]) {
    test(`paste refreshes a same-key ${presentation} without another build`, function (assert) {
      const original = { id: "a", name: "Old label" };
      const replacement = { id: "a", name: "New label" };
      const state = trackedObject({
        options: [
          presentation === "explicit label"
            ? selectOption(original, { label: "Old label" })
            : original,
        ],
      });
      const engine = new SelectEngine({
        multiple: true,
        options: () => state.options,
      });
      engine.buildRows(engine.loadOptions(engine.loadContext));
      state.options = [
        presentation === "explicit label"
          ? selectOption(original, { label: "New label" })
          : replacement,
      ];

      assert.deepEqual(
        engine.parsePaste("Old label | unknown"),
        [],
        `paste no longer matches the superseded ${presentation}`
      );
      const pasted = engine.parsePaste("New label | unknown");
      assert.strictEqual(pasted?.length, 1, "paste matches the current label");
      assert.strictEqual(
        pasted?.[0]?.record,
        presentation === "explicit label" ? original : replacement,
        "the match carries the current source record"
      );
    });
  }

  test("paste refreshes same-key disabled settings without another build", function (assert) {
    const record = { id: "a", name: "Apple" };
    const other = { id: "b", name: "Banana" };
    const state = trackedObject({ options: [record, other] });
    const engine = new SelectEngine({
      multiple: true,
      options: () => state.options,
    });
    engine.buildRows(engine.loadOptions(engine.loadContext));
    state.options = [selectOption(record, { disabled: true }), other];

    assert.deepEqual(
      engine.parsePaste("Apple | Banana")?.map((input) => input.record.id),
      [other.id],
      "paste skips the option disabled since the last build"
    );
  });

  for (const reset of ["filter", "reload"]) {
    test(`paste drops displayed page options after a ${reset} reset`, async function (assert) {
      const record = { id: "a", name: "Apple" };
      const engine = new SelectEngine({
        multiple: true,
        load: () => [record],
      });
      engine.buildRows(await engine.loadOptions(engine.loadContext));
      if (reset === "filter") {
        engine.setFilter("another query");
      } else {
        engine.reload();
      }

      assert.deepEqual(
        engine.parsePaste("Apple | unknown"),
        [],
        `paste cannot match an option from the page discarded by ${reset}`
      );
    });
  }

  test("same-key extras preserve resolved option identity across unchanged builds", function (assert) {
    const source = { id: "a", name: "Source" };
    const extra = { id: "a", name: "Extra" };
    const state = trackedObject({ extras: [extra] });
    const engine = new SelectEngine({
      options: [source],
      extraOptions: () => state.extras,
    });
    const options = engine.loadOptions(engine.loadContext);
    const rows = engine.buildRows(options);
    const item = rows[0]?.resolved;
    assert.strictEqual(
      rows.length,
      1,
      "the extra owns the only displayed slot"
    );
    assert.strictEqual(
      item?.record,
      source,
      "the source record stays canonical"
    );
    assert.strictEqual(
      item?.label,
      "Extra",
      "the extra supplies the displayed label"
    );

    for (let build = 2; build <= 3; build++) {
      assert.strictEqual(
        engine.buildRows(options)[0]?.resolved,
        item,
        `unchanged build ${build} reuses the displayed extra resolved option`
      );
    }

    state.extras = [{ id: "a", name: "Changed extra" }];
    const changed = engine.buildRows(options)[0]?.resolved;
    assert.notStrictEqual(
      changed,
      item,
      "changed extra presentation replaces the resolved option"
    );
    assert.strictEqual(
      changed?.label,
      "Changed extra",
      "the new extra label reaches the resolved option"
    );
    assert.strictEqual(
      changed?.record,
      source,
      "the replacement extra keeps the canonical record"
    );
    assert.strictEqual(
      engine.buildRows(options)[0]?.resolved,
      changed,
      "the changed extra resolved option is reused on the next unchanged build"
    );
  });

  test("paste matches a displayed content label after its local source is filtered out", function (assert) {
    const local = { id: "a", name: "Apple" };
    const canonical = { id: "a", name: "Canonical" };
    const copy = { id: "a", name: "Apple" };
    customize((spec) => spec.content(() => [copy]));
    const engine = new SelectEngine({
      multiple: true,
      options: [local],
      valueRecords: [canonical],
    });
    engine.setFilter("no matching fruit");
    const options = engine.filteredOptions;
    assert.strictEqual(
      options.length,
      0,
      "filtering excludes the local source input"
    );
    const rows = engine.buildRows(options);
    assert.strictEqual(rows.length, 1, "content injects one displayed row");
    assert.strictEqual(
      rows[0]?.resolved?.label,
      "Apple",
      "the displayed content label is Apple"
    );
    assert.strictEqual(
      rows[0]?.record,
      canonical,
      "the displayed copy keeps the canonical record"
    );

    const pasted = engine.parsePaste("Apple | unknown");
    assert.strictEqual(
      pasted?.length,
      1,
      "paste matches the displayed Apple label even though the local input is filtered out"
    );
    assert.strictEqual(
      pasted?.[0]?.record,
      canonical,
      "the pasted match carries the canonical record"
    );
    assert.deepEqual(
      engine.parsePaste("Canonical | unknown"),
      [],
      "the canonical label does not replace the displayed content label for paste"
    );
  });

  test("shadowing extras preserve source presentation and inherited actions with hideSelected", function (assert) {
    const source = { id: "a", name: "Source" };
    const extra = { ...source };
    const onSelect = sinon.spy();
    const engine = new SelectEngine({
      value: "a",
      hideSelected: true,
      options: [
        selectOption(source, {
          label: "Content alias",
          description: "Content detail",
        }),
      ],
      valueRecords: [selectOption(source, { onSelect })],
      extraOptions: () => [extra],
    });
    const [row] = engine.buildRows(engine.loadOptions(engine.loadContext));

    assert.strictEqual(
      row?.resolved?.label,
      "Content alias",
      "the visible extra preserves the source label with hideSelected"
    );
    assert.strictEqual(
      row?.resolved?.description,
      "Content detail",
      "the visible extra preserves the source description with hideSelected"
    );

    engine.activate(row.option);

    assert.true(onSelect.calledOnce, "the visible extra still runs its action");
  });
});
module(
  "Unit | ui-kit | select | SelectEngine | local inputs",
  function (hooks) {
    setupTest(hooks);

    function snapshot(engine) {
      const options = engine.loadOptions(engine.loadContext);
      return {
        options,
        rows: engine.buildRows(engine.listInputs(options, engine.filter)),
      };
    }

    function assertSnapshot(assert, engine, current, multiple = false) {
      for (const option of current.options) {
        const record = option.record;
        const row = current.rows.find(
          (candidate) => candidate.value === record.id
        );
        assert.strictEqual(
          row?.record,
          record,
          `row ${record.id} uses the current local input`
        );
        assert.strictEqual(
          row?.resolved?.record,
          record,
          `resolved option ${record.id} uses the current local input`
        );
        assertRecord(assert, engine, record, option, multiple);
        assert.strictEqual(
          engine.resolvedOptionFor(record.id, { kind: "list", input: option }),
          row?.resolved,
          `listed resolved option ${record.id} is reused across reads`
        );
        const held = engine.resolvedOptionFor(record.id, {
          kind: "held",
          input: option,
        });
        assert.strictEqual(
          engine.resolvedOptionFor(record.id, { kind: "held", input: option }),
          held,
          `held resolved option ${record.id} is reused within its own view`
        );
      }
    }

    test("use one record per key within a list build", function (assert) {
      const engine = new SelectEngine({
        options: () => [
          { id: "a", name: "Alpha" },
          { id: "b", name: "Beta" },
        ],
      });
      const current = snapshot(engine);

      assert.strictEqual(current.rows.length, 2, "both keys produce a row");
      for (const row of current.rows) {
        assert.strictEqual(
          row.record,
          row.resolved.record,
          `row ${row.value} and its resolved option share a record within one build`
        );
      }
      assertSnapshot(assert, engine, current);
    });

    for (const firstRead of ["list", "resolution"]) {
      test(`reuse records and resolved options with ${firstRead} read first`, function (assert) {
        const engine = new SelectEngine({
          value: "a",
          options: () => [
            { id: "a", name: "Alpha" },
            { id: "b", name: "Beta" },
          ],
        });
        const first =
          firstRead === "list"
            ? engine.loadOptions(engine.loadContext)[0].record
            : engine.resolveSingleSync("a");
        const before = snapshot(engine);
        assert.strictEqual(
          before.options[0].record,
          first,
          "the first reader and the loaded snapshot share the local record"
        );
        assertSnapshot(assert, engine, before);
        const held = engine.resolvedOptionFor("a", {
          kind: "held",
          input: first,
        });

        const rebuilt = engine.buildRows(before.options);
        const reread = snapshot(engine);
        for (let index = 0; index < before.rows.length; index++) {
          assert.strictEqual(
            rebuilt[index].resolved,
            before.rows[index].resolved,
            "rebuilding the same snapshot keeps the listed resolved option"
          );
          assert.strictEqual(
            reread.options[index].record,
            before.options[index].record,
            "loading unchanged inputs keeps each record"
          );
          assert.strictEqual(
            reread.rows[index].resolved,
            before.rows[index].resolved,
            "building a reread snapshot keeps each listed resolved option"
          );
        }
        assert.strictEqual(
          engine.resolvedOptionFor("a", { kind: "held", input: first }),
          held,
          "list builds do not replace the held view's resolved option"
        );
        assertSnapshot(assert, engine, reread);
      });
    }

    test("refresh all surfaces when a tracked builder field changes", function (assert) {
      const state = trackedObject({ label: "Before", unrelated: 0 });
      const engine = new SelectEngine({
        value: "a",
        options: () => [{ id: "a", name: state.label }],
      });
      const view = createCache(() => snapshot(engine));
      const before = getValue(view);
      assert.strictEqual(
        before.rows[0].resolved.label,
        "Before",
        "the initial label is drawn"
      );

      state.label = "After";
      const after = getValue(view);
      assert.notStrictEqual(
        after,
        before,
        "the builder's tracked read invalidates its consumer"
      );
      assert.notStrictEqual(
        after.options[0].record,
        before.options[0].record,
        "the changed builder produces a new record for the same key"
      );
      assert.strictEqual(
        after.rows[0].resolved.label,
        "After",
        "the refreshed resolved option draws the new label"
      );
      assertSnapshot(assert, engine, after);
      assert.notStrictEqual(
        after.rows[0].resolved,
        before.rows[0].resolved,
        "the new record replaces the listed resolved option"
      );
      assert.strictEqual(
        engine.resolvedOptionFor("a", {
          kind: "held",
          input: before.options[0],
        }).record,
        after.options[0].record,
        "a retained held input also reads the new local record"
      );

      state.unrelated++;
      assert.strictEqual(
        getValue(view),
        after,
        "state the builder does not read leaves the consumer cached"
      );
      assertSnapshot(assert, engine, snapshot(engine));
      assert.strictEqual(
        engine.resolveSingleSync("a"),
        after.options[0].record,
        "an unrelated change keeps the current record"
      );

      state.label = "Before";
      const returned = getValue(view);
      assert.strictEqual(
        returned.rows[0].resolved.label,
        "Before",
        "returning to an earlier label still invalidates"
      );
      assert.notStrictEqual(
        returned.options[0].record,
        before.options[0].record,
        "a later generation does not resurrect an older record with equal fields"
      );
      assertSnapshot(assert, engine, returned);
    });

    test("refresh when the builder reads changed config", function (assert) {
      const state = trackedObject({ prefix: "Before" });
      const engine = new SelectEngine({
        kind: "local-inputs",
        get kindConfig() {
          return { prefix: state.prefix };
        },
        options: (config) => [{ id: "a", name: config.prefix }],
      });
      const view = createCache(() => snapshot(engine));
      const before = getValue(view);
      assert.strictEqual(
        before.rows[0].resolved.label,
        "Before",
        "the builder reads the resolved config"
      );

      state.prefix = "After";
      const after = getValue(view);
      assert.notStrictEqual(
        after,
        before,
        "a config dependency invalidates the consumer"
      );
      assert.strictEqual(
        after.rows[0].resolved.label,
        "After",
        "the builder receives the refreshed config"
      );
      assert.notStrictEqual(
        after.options[0].record,
        before.options[0].record,
        "the new config produces a new record"
      );
      assertSnapshot(assert, engine, after);
      assertSnapshot(assert, engine, snapshot(engine));
    });

    test("follow tracked collection edits without retaining removed keys", function (assert) {
      const source = trackedArray([{ id: "a", name: "Alpha" }]);
      const engine = new SelectEngine({
        options: () => source.map((record) => ({ ...record })),
      });
      const view = createCache(() => snapshot(engine));
      const before = getValue(view);
      assert.deepEqual(
        before.rows.map((row) => row.value),
        ["a"],
        "the builder reads the initial collection"
      );

      source.push({ id: "b", name: "Beta" });
      const appended = getValue(view);
      assert.deepEqual(
        appended.rows.map((row) => row.value),
        ["a", "b"],
        "an in-place append invalidates the allocating builder"
      );
      assert.notStrictEqual(
        appended.options[0].record,
        before.options[0].record,
        "the new builder result replaces even an existing key's record"
      );
      assertSnapshot(assert, engine, appended);

      source[0] = { id: "a", name: "Changed alpha" };
      const replaced = getValue(view);
      assert.strictEqual(
        replaced.rows[0].resolved.label,
        "Changed alpha",
        "an in-place replacement refreshes the same key"
      );
      assertSnapshot(assert, engine, replaced);

      source.splice(0, 1);
      const removed = getValue(view);
      assert.deepEqual(
        removed.rows.map((row) => row.value),
        ["b"],
        "an in-place removal changes membership"
      );
      assert.strictEqual(
        engine.resolveSingleSync("a"),
        undefined,
        "a removed local key is not retained in the lookup"
      );
      assertSnapshot(assert, engine, removed);
    });

    test("keep records and held resolved options across filtering and reloads", function (assert) {
      const engine = new SelectEngine({
        value: "a",
        options: () => [
          { id: "a", name: "Alpha" },
          { id: "b", name: "Beta" },
        ],
      });
      const before = snapshot(engine);
      const [alpha, beta] = before.options.map((option) => option.record);
      const held = engine.resolvedOptionFor("a", {
        kind: "held",
        input: alpha,
      });
      engine.setFilter("alpha");
      const filtered = snapshot(engine);

      assert.deepEqual(
        filtered.rows.map((row) => row.value),
        ["a"],
        "the query changes displayed membership"
      );
      assert.strictEqual(
        engine.total,
        1,
        "the query changes the displayed total"
      );
      assert.strictEqual(
        engine.loadedCount,
        1,
        "the query changes the displayed loaded count"
      );
      assert.strictEqual(
        filtered.rows[0].record,
        alpha,
        "filtering does not rebuild the local record"
      );
      assert.strictEqual(
        filtered.rows[0].resolved,
        before.rows[0].resolved,
        "filtering keeps the visible key's listed resolved option"
      );
      assert.strictEqual(
        engine.resolveSingleSync("b"),
        beta,
        "a filtered-out key still resolves to the same local record"
      );
      assert.strictEqual(
        engine.resolvedOptionFor("a", { kind: "held", input: alpha }),
        held,
        "filtering keeps the held view's resolved option"
      );

      engine.reload();
      const reloaded = snapshot(engine);
      assert.strictEqual(
        reloaded.rows[0].record,
        alpha,
        "reload keeps unchanged builder inputs"
      );
      assert.strictEqual(
        reloaded.rows[0].resolved,
        before.rows[0].resolved,
        "reload keeps the same listed resolved option"
      );
      engine.setFilter("");
      const restored = snapshot(engine);
      assert.deepEqual(
        restored.rows.map((row) => row.value),
        ["a", "b"],
        "clearing the query restores both keys"
      );
      assertSnapshot(assert, engine, restored);
      assert.strictEqual(
        restored.options[1].record,
        beta,
        "a hidden key returns with its original record"
      );
    });

    for (const multiple of [false, true]) {
      test(`share ${multiple ? "multi" : "single"} change records with rows and resolution`, function (assert) {
        const state = trackedObject({ label: "Before" });
        const onChange = sinon.spy();
        const engine = new SelectEngine(
          {
            multiple,
            get value() {
              return multiple ? ["a"] : null;
            },
            options: () => [
              { id: "a", name: `${state.label} alpha` },
              { id: "b", name: `${state.label} beta` },
            ],
          },
          { onChange }
        );
        const current = snapshot(engine);
        const [alpha, beta] = current.options.map((option) => option.record);
        engine.select(current.rows[1].option);

        assert.true(onChange.calledOnce, "an enabled pick emits once");
        assert.deepEqual(
          onChange.firstCall.args[0],
          multiple ? ["a", "b"] : "b",
          "the pick emits the expected values"
        );
        const payload = onChange.firstCall.args[1];
        const expected = multiple ? [alpha, beta] : [beta];
        const emitted = multiple ? payload : [payload];
        for (const [index, record] of expected.entries()) {
          assert.strictEqual(
            emitted[index],
            record,
            `onChange receives local record ${record.id} from the loaded input`
          );
        }
        const resolved = engine.resolveSelection(multiple ? ["a", "b"] : "b");
        const resolvedRecords = multiple ? resolved : [resolved];
        for (const [index, record] of expected.entries()) {
          assert.strictEqual(
            resolvedRecords[index],
            record,
            `selection resolution returns local record ${record.id} synchronously`
          );
        }
        assertSnapshot(assert, engine, current, multiple);

        state.label = "After";
        const refreshed = snapshot(engine);
        const [nextAlpha, nextBeta] = refreshed.options.map(
          (option) => option.record
        );
        assert.notStrictEqual(
          nextBeta,
          beta,
          "the tracked change replaces the record before the next pick"
        );
        engine.select(refreshed.rows[1].option);
        assert.strictEqual(
          onChange.callCount,
          2,
          "the refreshed enabled pick emits again"
        );
        const nextPayload = onChange.lastCall.args[1];
        const nextExpected = multiple ? [nextAlpha, nextBeta] : [nextBeta];
        const nextEmitted = multiple ? nextPayload : [nextPayload];
        for (const [index, record] of nextExpected.entries()) {
          assert.strictEqual(
            nextEmitted[index],
            record,
            `the later onChange emits refreshed local record ${record.id}`
          );
        }
        assertSnapshot(assert, engine, refreshed, multiple);
      });
    }

    for (const source of ["static array", "paged source"]) {
      test(`caching leaves the ${source} record and resolved option identities unchanged`, async function (assert) {
        const alpha = { id: "a", name: "Alpha" };
        const beta = { id: "b", name: "Beta" };
        const options = [alpha, beta];
        const load = sinon.spy(() => options);
        const engine = new SelectEngine(
          mergeArgs(source === "static array" ? { options } : { load })
        );
        const loaded = await engine.loadOptions(engine.loadContext);
        const current = { options: loaded, rows: engine.buildRows(loaded) };
        assertSnapshot(assert, engine, current);
        const rebuilt = engine.buildRows(loaded);
        const reread = await engine.loadOptions(engine.loadContext);
        for (let index = 0; index < options.length; index++) {
          assert.strictEqual(
            current.rows[index].record,
            options[index],
            "the original source record is preserved"
          );
          assert.strictEqual(
            rebuilt[index].resolved,
            current.rows[index].resolved,
            "an unchanged build reuses the listed resolved option"
          );
          assert.strictEqual(
            reread[index].record,
            options[index],
            "a repeated load preserves the original record"
          );
        }
        assert.strictEqual(
          load.callCount,
          source === "static array" ? 0 : 1,
          "reads and builds do not introduce extra page requests"
        );
      });
    }
  }
);
module("Unit | ui-kit | select | SelectEngine | held view", function (hooks) {
  setupTest(hooks);

  test("merges complementary sources and derives precedence afresh", async function (assert) {
    const record = { id: "a", name: "Record" };
    const state = trackedObject({
      value: null,
      records: [],
      options: [],
      content: false,
      extras: [],
    });
    customize((spec) =>
      spec.content((options) =>
        options.map((option) =>
          state.content ? option.with({ label: "Content" }) : option
        )
      )
    );
    const engine = new SelectEngine(
      {
        get value() {
          return state.value;
        },
        options: () => state.options,
        get valueRecords() {
          return state.records;
        },
        extraOptions: () => state.extras,
        resolveValue: () =>
          selectOption(record, {
            label: "Answer",
            icon: "reply",
            description: "Answer detail",
          }),
      },
      { onChange: (value) => (state.value = value) }
    );
    await engine.resolveSelection(record.id);
    engine.select(selectOption(record, { label: "Pick" }));
    const item = () => engine.heldOption(record);
    assert.strictEqual(
      item()?.label,
      "Pick",
      "the pick beats the matching answer"
    );
    assert.strictEqual(
      item()?.icon,
      "reply",
      "the pick does not erase the answer's icon"
    );
    assert.strictEqual(
      item()?.description,
      "Answer detail",
      "the matching answer complements the pick"
    );

    state.records = [selectOption(record, { label: "Provided" })];
    assert.strictEqual(
      item()?.label,
      "Provided",
      "valueRecords beats the pick"
    );
    state.options = [selectOption(record, { label: "Source", icon: "star" })];
    assert.strictEqual(
      item()?.label,
      "Source",
      "the held source input beats valueRecords"
    );
    state.content = true;
    assert.strictEqual(
      item()?.label,
      "Content",
      "native content beats the source"
    );
    assert.strictEqual(
      item()?.icon,
      "star",
      "content keeps a complementary source icon"
    );
    state.extras = [
      selectOption({ id: "a", name: "Extra copy" }, { label: "Extra" }),
    ];
    assert.strictEqual(
      item()?.label,
      "Extra",
      "at-rest extras beat native content"
    );
    assert.strictEqual(
      item()?.record,
      record,
      "no contribution replaces the key's record"
    );
    assert.strictEqual(
      item()?.description,
      "Answer detail",
      "a silent higher source never erases a property"
    );

    state.extras = [];
    assert.strictEqual(
      item()?.label,
      "Content",
      "removing an extra reveals content"
    );
    state.content = false;
    assert.strictEqual(
      item()?.label,
      "Source",
      "removing content reveals the source"
    );
    state.options = [];
    assert.strictEqual(
      item()?.label,
      "Provided",
      "removing the source reveals valueRecords"
    );
    state.records = [];
    assert.strictEqual(
      item()?.label,
      "Pick",
      "removing valueRecords reveals the held pick"
    );
    assert.strictEqual(
      item()?.icon,
      "reply",
      "removed source properties do not accumulate"
    );
  });

  test("copies add presentation but retain the ledger record and the requesting floor", function (assert) {
    const record = Object.freeze({
      id: "a",
      title: "Canonical",
      glyph: "star",
      detail: "Canonical detail",
    });
    const stale = { ...record, title: "Stale" };
    customize((spec) =>
      spec.content((options) =>
        options.map((option) => ({
          ...option.record,
          title: "Content copy",
          glyph: "heart",
          detail: "Content detail",
        }))
      )
    );
    const engine = new SelectEngine({
      get value() {
        return record.id;
      },
      valueRecords: [record],
      options: [],
      labelField: "title",
      iconField: "glyph",
      descriptionField: "detail",
    });
    const item = engine.heldOption(stale);
    assert.strictEqual(
      item?.label,
      "Content copy",
      "changed copy fields become explicit properties"
    );
    assert.strictEqual(
      item?.icon,
      "heart",
      "the copied icon is carried without rendering"
    );
    assert.strictEqual(
      item?.description,
      "Content detail",
      "the copied description becomes a property"
    );
    assert.strictEqual(
      item?.record,
      record,
      "the authoritative record beats the passed stale floor and the content copy"
    );
    assert.strictEqual(
      engine.resolveSelection(record.id),
      record,
      "the data edge still returns that record"
    );
    assert.strictEqual(
      record.title,
      "Canonical",
      "content never mutates the record"
    );

    const floor = { id: "floor", title: "Floor" };
    const floorEngine = new SelectEngine({
      options: [],
      get value() {
        return floor.id;
      },
      labelField: "title",
    });
    assert.strictEqual(
      floorEngine.heldOption(floor)?.record,
      floor,
      "the requesting record is the floor when the ledger knows nothing"
    );
  });

  test("runs over held inputs at an empty filter without loading or consuming pages", async function (assert) {
    const held = { id: "held", name: "Held" };
    const page = { id: "page", name: "Unheld page" };
    const load = sinon.spy(() => [page]);
    const content = sinon.spy((options, { filter, control }) =>
      options.map((option) =>
        option.with({
          label: `${filter}/${control.filter}/${options.map((input) => input.record.id).join(",")}`,
        })
      )
    );
    const extras = sinon.spy(({ filter }) => [
      selectOption(held, { icon: filter === "" ? "star" : "xmark" }),
    ]);
    customize((spec) => spec.content(content));
    const engine = new SelectEngine({
      get value() {
        return held.id;
      },
      valueRecords: [held],
      load,
      extraOptions: extras,
    });
    engine.setFilter("live");
    const view = createCache(() => engine.heldOption(held));
    const before = getValue(view);
    assert.strictEqual(
      before?.label,
      "//held",
      "both filters are empty and only held inputs reach content"
    );
    assert.strictEqual(before?.icon, "star", "extras use an empty filter too");
    assert.true(
      load.notCalled,
      "reading the closed held view never starts a load"
    );
    const contentRuns = content.callCount;
    await engine.loadOptions(engine.loadContext);
    assert.strictEqual(
      getValue(view),
      before,
      "an unrelated page does not invalidate the held view"
    );
    assert.strictEqual(
      content.callCount,
      contentRuns,
      "the held view never consumes the paged accumulator"
    );
    assert.strictEqual(
      load.callCount,
      1,
      "only the explicit list request loaded"
    );
    assert.true(
      extras.args.every(([snapshot]) => snapshot.filter === ""),
      "every held extras evaluation is at rest"
    );
    const local = new SelectEngine({
      options: [held, page],
      get value() {
        return held.id;
      },
    });
    local.setFilter("live");
    assert.strictEqual(
      local.heldOption(held)?.label,
      "//held",
      "a complete local source also contributes only its held inputs to content"
    );
  });

  test("a held option is let go once its value leaves, so returning gives a fresh one", function (assert) {
    const sam = { id: "sam", name: "Sam" };
    const alex = { id: "alex", name: "Alex" };
    const state = trackedObject({ value: ["sam", "alex"] });
    const engine = new SelectEngine({
      multiple: true,
      options: [sam, alex],
      get value() {
        return state.value;
      },
    });
    const first = engine.heldOption(sam);
    const stayed = engine.heldOption(alex);
    assert.strictEqual(
      engine.heldOption(sam),
      first,
      "an unchanged held value keeps its option"
    );
    // A read while Sam is gone, as a render would do, lets Sam's option go.
    state.value = ["alex"];
    engine.heldOption(alex);
    state.value = ["alex", "sam"];
    const returned = engine.heldOption(sam);
    assert.notStrictEqual(
      returned,
      first,
      "the option kept while Sam was held was let go when Sam left"
    );
    assert.strictEqual(
      returned.label,
      "Sam",
      "the fresh option shows the same value"
    );
    assert.strictEqual(
      engine.heldOption(alex),
      stayed,
      "a value that stayed held keeps its option"
    );
  });

  test("typing cannot borrow live list properties or its memo", function (assert) {
    const record = { id: "a", name: "Record" };
    const input = selectOption(record, { description: "Source detail" });
    customize((spec) =>
      spec.content((options, { filter, control }) =>
        options.map((option) =>
          option.with({
            label: filter || "At rest",
            icon: control.filter ? "xmark" : "star",
          })
        )
      )
    );
    const engine = new SelectEngine({
      options: [input],
      get value() {
        return record.id;
      },
    });
    const before = engine.heldOption(record);
    assert.strictEqual(
      before?.label,
      "At rest",
      "held content is available before a list build"
    );
    for (const query of ["first", "second", ""]) {
      engine.setFilter(query);
      const [row] = engine.buildRows([input]);
      const listedLabel = query || "At rest";
      assert.strictEqual(
        row.resolved.label,
        listedLabel,
        "the list sees its own filter"
      );
      const held = engine.heldOption(record);
      assert.strictEqual(
        held?.label,
        "At rest",
        "typing never changes the held label"
      );
      assert.strictEqual(
        held?.icon,
        "star",
        "typing never changes the held icon"
      );
      assert.strictEqual(
        held?.description,
        "Source detail",
        "typing never changes complementary properties"
      );
      assert.strictEqual(
        held,
        before,
        "the held memo survives list builds and typing"
      );
      assert.strictEqual(
        row.resolved.record,
        held?.record,
        "both views still share the record"
      );
    }
  });

  for (const viaExtra of [false, true]) {
    test(`a row picked under a query leaves its query-only settings in the list${viaExtra ? ", also through an extra that covers it" : ""}`, async function (assert) {
      const record = { id: "a", name: "Record" };
      const input = selectOption(record, { description: "Source detail" });
      customize((spec) =>
        spec.content((options, { filter }) =>
          options.map((option) =>
            filter ? option.with({ label: `Results for ${filter}` }) : option
          )
        )
      );
      // Only a search finds the record, so at rest the chip has nothing but the pick to go on.
      const { engine } = controlledEngine({
        load: async (filter) => (filter ? [input] : []),
        extraOptions: viaExtra
          ? ({ filter }) => (filter ? [{ id: "a", name: "Record" }] : [])
          : undefined,
      });

      engine.setFilter("q");
      const [row] = engine.buildRows(
        await engine.loadOptions(engine.loadContext)
      );
      assert.strictEqual(
        row.resolved.label,
        "Results for q",
        "the row is listed"
      );
      engine.select(row.option);
      engine.setFilter("");

      const held = engine.heldOption(record);
      assert.strictEqual(held.label, "Record", "the chip shows no query label");
      assert.strictEqual(
        held.description,
        "Source detail",
        "the chip keeps what the source gave the option"
      );
    });
  }

  test("retains inputs dropped by a native content step", function (assert) {
    const records = [
      { id: "a", name: "Keep" },
      { id: "b", name: "Dropped" },
    ];
    const options = [
      records[0],
      selectOption(records[1], { label: "Held B", icon: "star" }),
    ];
    customize((spec) =>
      spec.content((inputs) =>
        inputs
          .filter((option) => option.record.id !== "b")
          .map((option) => option.with({ label: "Content A" }))
      )
    );
    const engine = new SelectEngine({
      options,
      multiple: true,
      value: ["a", "b"],
    });
    assert.strictEqual(
      engine.heldOption(records[1])?.label,
      "Held B",
      "dropping a held input preserves its original presentation"
    );
    assert.strictEqual(
      engine.heldOption(records[1])?.icon,
      "star",
      "the dropped input keeps its properties"
    );
    assert.strictEqual(
      engine.heldOption(records[1])?.record,
      records[1],
      "the dropped held record remains intact"
    );
    assert.strictEqual(
      engine.heldOption(records[0])?.label,
      "Content A",
      "surviving inputs receive content properties"
    );
    assert.deepEqual(
      engine.buildRows(options).map((row) => row.value),
      ["a"],
      "the same step really removes B from the list"
    );
  });

  test("re-derives tracked content and control.pending while closed", async function (assert) {
    const record = { id: "a", name: "Record" };
    const state = trackedObject({ label: "Before" });
    customize((spec) =>
      spec.content((options, { control }) =>
        options.map((option) =>
          option.with({
            label: state.label,
            icon: control.pending ? "spinner" : "star",
          })
        )
      )
    );
    const load = sinon.spy(() => []);
    const engine = new SelectEngine({
      load,
      valueRecords: [record],
      get value() {
        return record.id;
      },
    });
    const view = createCache(() => engine.heldOption(record));
    assert.strictEqual(
      getValue(view)?.icon,
      "star",
      "closed content reads idle control state"
    );
    state.label = "After";
    assert.strictEqual(
      getValue(view)?.label,
      "After",
      "tracked content dependencies invalidate the held view"
    );
    const gate = deferred();
    const updating = engine.update(() => gate.promise);
    try {
      assert.true(engine.pending, "the update is pending");
      assert.strictEqual(
        getValue(view)?.icon,
        "spinner",
        "pending invalidates the closed view"
      );
      assert.true(load.notCalled, "pending presentation starts no list load");
    } finally {
      gate.resolve();
      await updating;
    }
    assert.strictEqual(
      getValue(view)?.icon,
      "star",
      "settling invalidates the closed view again"
    );
    assert.strictEqual(
      getValue(view)?.record,
      record,
      "presentation updates retain the record"
    );
  });

  test("respects empty properties and null removal without retaining old content", function (assert) {
    const record = {
      id: "a",
      title: "Derived",
      glyph: "star",
      detail: "Derived detail",
    };
    const state = trackedObject({ suppress: true });
    const input = selectOption(record, {
      label: "Source",
      icon: "heart",
      description: "Source detail",
    });
    customize((spec) =>
      spec.content((options) =>
        options.map((option) =>
          option.with({
            label: state.suppress ? "" : null,
            icon: state.suppress ? "" : null,
            description: state.suppress ? "" : null,
          })
        )
      )
    );
    const engine = new SelectEngine({
      options: [input],
      get value() {
        return record.id;
      },
      labelField: "title",
      iconField: "glyph",
      descriptionField: "detail",
    });
    const empty = engine.heldOption(record);
    assert.strictEqual(
      empty?.label,
      "",
      "an explicit empty label suppresses the field"
    );
    assert.strictEqual(
      empty?.properties.icon,
      "",
      "the empty icon property is retained explicitly"
    );
    assert.strictEqual(
      empty?.icon,
      undefined,
      "an empty icon carries no drawable icon"
    );
    assert.strictEqual(
      empty?.properties.description,
      "",
      "an empty description remains explicit"
    );
    state.suppress = false;
    const derived = engine.heldOption(record);
    assert.strictEqual(
      derived?.label,
      "Derived",
      "null removes the source's explicit label"
    );
    assert.strictEqual(
      derived?.icon,
      "star",
      "null restores derivation through iconField"
    );
    assert.strictEqual(
      derived?.description,
      "Derived detail",
      "null restores derivation through descriptionField"
    );
  });

  test("leaves resolution and descriptors independent of presentation", function (assert) {
    const state = trackedObject({ label: "Before", detail: "Before detail" });
    const record = {
      id: "a",
      get name() {
        return state.label;
      },
      get detail() {
        return state.detail;
      },
    };
    customize((spec) =>
      spec.content((options) =>
        options.map((option) =>
          option.with({ label: `Content ${state.label}` })
        )
      )
    );
    const engine = new SelectEngine({
      options: [record],
      get value() {
        return record.id;
      },
      descriptionField: "detail",
    });
    let runs = 0;
    const data = createCache(() => {
      runs++;
      const resolved = engine.resolveSelection(record.id);
      return { resolved, rows: engine.describeRecords([resolved]) };
    });
    const before = getValue(data);
    assert.strictEqual(
      engine.heldOption(record)?.label,
      "Content Before",
      "presentation is read through the held resolved option outside data"
    );
    assert.strictEqual(
      before.resolved,
      record,
      "resolveSelection returns the record only"
    );
    assert.strictEqual(
      before.rows[0].record,
      record,
      "descriptors carry the record"
    );
    assert.strictEqual(
      before.rows[0].resolved,
      undefined,
      "descriptors do not capture a resolved option"
    );
    state.label = "After";
    state.detail = "After detail";
    assert.strictEqual(
      engine.heldOption(record)?.label,
      "Content After",
      "held content re-derives presentation"
    );
    assert.strictEqual(
      engine.heldOption(record)?.description,
      "After detail",
      "record presentation updates outside data too"
    );
    assert.strictEqual(
      getValue(data),
      before,
      "presentation leaves held async data intact"
    );
    assert.strictEqual(
      runs,
      1,
      "neither presentation read enters the data computation"
    );
  });

  test("unresolved options derive no icon or description and can be named by content", function (assert) {
    const state = trackedObject({ named: false });
    customize((spec) =>
      spec.content((options) =>
        options.map((option) =>
          state.named
            ? { ...option.record, name: "Unavailable choice" }
            : option
        )
      )
    );
    const engine = new SelectEngine({
      options: [],
      value: "missing",
      iconField: "glyph",
      descriptionField: "detail",
      createUnresolvedRecord: (id) => ({
        id,
        name: "Missing record",
        glyph: "star",
        detail: "Must not derive",
      }),
    });
    const fallback = engine.resolveSelection("missing");
    const item = engine.heldOption(fallback);
    assert.true(
      item?.unresolved,
      "the held resolved option reports unresolved state"
    );
    assert.strictEqual(
      item?.label,
      "Missing record",
      "a caller-named fallback keeps its name"
    );
    assert.strictEqual(
      item?.icon,
      undefined,
      "an unresolved option never derives an icon"
    );
    assert.strictEqual(
      item?.description,
      undefined,
      "an unresolved option never derives a description"
    );
    state.named = true;
    const named = engine.heldOption(fallback);
    assert.strictEqual(
      named?.label,
      "Unavailable choice",
      "content can name the unresolved held resolved option explicitly"
    );
    assert.true(
      named?.unresolved,
      "naming the resolved option never resolves its record"
    );
    assert.strictEqual(
      named?.record,
      fallback,
      "content never replaces the unresolved fallback"
    );
  });

  test("reload eviction invalidates held resolution and retries an unresolved value", async function (assert) {
    const record = { id: "a", name: "Recovered" };
    const resolveValue = sinon
      .stub()
      .onFirstCall()
      .returns(undefined)
      .onSecondCall()
      .returns(record);
    const engine = new SelectEngine({
      options: [],
      get value() {
        return record.id;
      },
      resolveValue,
    });
    const selection = createCache(() => engine.resolveSelection(record.id));
    const fallback = await getValue(selection);
    assert.true(
      engine.isUnresolvedRecord(fallback),
      "the first attempt is unresolved"
    );
    engine.reload();
    const recovered = await getValue(selection);
    assert.strictEqual(
      resolveValue.callCount,
      2,
      "evicting a fallback retries held async data"
    );
    assert.strictEqual(
      recovered,
      record,
      "the retried data returns the real record"
    );
    assert.strictEqual(
      engine.heldOption(recovered)?.label,
      "Recovered",
      "the held view follows the retried result"
    );
    assert.false(
      engine.heldOption(recovered)?.unresolved,
      "the retried resolved option is resolved"
    );
  });

  ["resolveSingleSync", "resolvedOptionFor"].forEach((surface) => {
    test(`isolation still lets ${surface} track page sightings for an unheld key`, async function (assert) {
      const held = { id: "held", name: "Held" };
      const floor = { id: "unheld", name: "Old list input" };
      const arrived = { id: "unheld", name: "Arrived" };
      const updated = { id: "unheld", name: "Updated" };
      let page = [arrived];
      const engine = new SelectEngine({
        get value() {
          return held.id;
        },
        valueRecords: [held],
        load: () => page,
      });
      const read = () =>
        surface === "resolveSingleSync"
          ? engine.resolveSingleSync(floor.id)
          : engine.resolvedOptionFor(floor.id, { kind: "list", input: floor })
              ?.record;
      const lookup = createCache(read);
      assert.strictEqual(
        getValue(lookup),
        surface === "resolveSingleSync" ? undefined : floor,
        "the tracked reader starts without a page sighting"
      );

      await engine.loadOptions(engine.loadContext);
      assert.strictEqual(
        read(),
        arrived,
        "an uncached reader sees the first page record for the unheld key"
      );
      assert.strictEqual(
        getValue(lookup),
        arrived,
        "the first page sighting refreshes the cached reader of the unheld key"
      );

      page = [updated];
      engine.setFilter("next");
      await engine.loadOptions(engine.loadContext);
      assert.strictEqual(
        getValue(lookup),
        updated,
        "a later page refreshes the same cached reader with the replacement record"
      );
      assert.strictEqual(
        engine.value,
        held.id,
        "the page key was never added to the held value"
      );
    });
  });
});
module(
  "Unit | ui-kit | select | SelectEngine | disabled picks",
  function (hooks) {
    setupTest(hooks);

    const paths = {
      "engine.select": (engine, input) => engine.select(input),
      "engine.toggle": (engine, input) => engine.toggle(input),
      "engine.activate": (engine, input) => engine.activate(input),
      "engine.selectMany": (engine, input) => engine.selectMany([input]),
      "control.select": (engine, input) => engine.control.select(input),
      "control.selectMany": (engine, input) =>
        engine.control.selectMany([input]),
      "scope.select": (engine, input) =>
        engine.update((scope) => scope.select(input)),
      "scope.selectMany": (engine, input) =>
        engine.update((scope) => scope.selectMany([input])),
    };

    for (const source of ["list", "valueRecords"]) {
      test(`every pick path refuses a bare record disabled by ${source} without staging it`, async function (assert) {
        for (const [path, pick] of Object.entries(paths)) {
          const record = { id: "blocked", name: "Unaccepted record" };
          const authority = { id: record.id, name: "Authoritative record" };
          const disabled = selectOption(authority, { disabled: true });
          const state = trackedObject({
            value: [],
            options: source === "list" ? [disabled] : [],
            records: source === "valueRecords" ? [disabled] : [],
          });
          const onChange = sinon.spy((value) => (state.value = value));
          const engine = new SelectEngine(
            {
              multiple: true,
              options: () => state.options,
              get valueRecords() {
                return state.records;
              },
              get value() {
                return state.value;
              },
            },
            { onChange }
          );

          await pick(engine, record);

          assert.strictEqual(
            onChange.callCount,
            0,
            `${path}: a merged disabled pick emits nothing`
          );
          assert.deepEqual(
            state.value,
            [],
            `${path}: the controlled value stays empty`
          );
          state.options = [];
          state.records = [];
          assert.strictEqual(
            engine.resolveSingleSync(record.id),
            undefined,
            `${path}: refusal leaves no accepted sighting after its source disappears`
          );
          state.value = [record.id];
          assert.strictEqual(
            engine.resolveSingleSync(record.id),
            undefined,
            `${path}: a later parent value cannot publish a refused staged record`
          );
          assert.strictEqual(
            engine.resolvedOptionFor(record.id, { kind: "held" }),
            undefined,
            `${path}: no refused input survives as a held resolved option`
          );
        }
      });

      test(`single selectMany continues after a bare record disabled by ${source}`, function (assert) {
        const blocked = { id: "blocked", name: "Blocked" };
        const enabled = { id: "enabled", name: "Enabled" };
        const disabled = selectOption(blocked, { disabled: true });
        const onChange = sinon.spy();
        const engine = new SelectEngine(
          {
            options: source === "list" ? [disabled, enabled] : [enabled],
            valueRecords: source === "valueRecords" ? [disabled] : [],
          },
          { onChange }
        );

        engine.control.selectMany([blocked, enabled]);

        assert.strictEqual(
          onChange.firstCall?.args[0],
          enabled.id,
          "the first eligible input wins instead of terminating at a refused key"
        );
        assert.strictEqual(onChange.callCount, 1, "single mode emits once");
        assert.strictEqual(
          onChange.firstCall?.args[1],
          enabled,
          "the accepted payload stays a record"
        );
      });

      test(`an explicit enabled ${source} outranks disabled pick settings`, function (assert) {
        const record = { id: "enabled", name: "Enabled" };
        const enabled = selectOption(record, { disabled: false });
        const onChange = sinon.spy();
        const engine = new SelectEngine(
          {
            options: source === "list" ? [enabled] : [],
            valueRecords: source === "valueRecords" ? [enabled] : [],
          },
          { onChange }
        );

        engine.control.select(selectOption(record, { disabled: true }));

        assert.strictEqual(
          onChange.firstCall?.args[0],
          record.id,
          "pick settings contribute below the explicit source state"
        );
        assert.strictEqual(
          onChange.firstCall?.args[1],
          record,
          "an enabled merged resolved option emits its record"
        );
        const onBatchChange = sinon.spy();
        const batch = new SelectEngine(
          {
            multiple: true,
            options: source === "list" ? [enabled] : [],
            valueRecords: source === "valueRecords" ? [enabled] : [],
          },
          { onChange: onBatchChange }
        );
        batch.control.selectMany([selectOption(record, { disabled: true })]);
        assert.deepEqual(
          onBatchChange.firstCall?.args[0],
          [record.id],
          "batch eligibility also uses merged precedence instead of the raw disabled wrapper"
        );
        assert.deepEqual(
          onBatchChange.firstCall?.args[1],
          [record],
          "the enabled batch emits records only"
        );
      });
    }

    test("own pick settings refuse an otherwise unknown key without leaving properties or a staged record", function (assert) {
      const record = { id: "blocked", name: "Blocked" };
      const state = trackedObject({ value: null });
      const onChange = sinon.spy((value) => (state.value = value));
      const engine = new SelectEngine(
        {
          options: [],
          get value() {
            return state.value;
          },
        },
        { onChange }
      );

      engine.control.select(
        selectOption(record, { disabled: true, description: "Refused input" })
      );

      assert.strictEqual(
        onChange.callCount,
        0,
        "the pick's own disabled state refuses an unknown key"
      );
      assert.strictEqual(state.value, null, "the value is unchanged");
      state.value = record.id;
      assert.strictEqual(
        engine.resolveSingleSync(record.id),
        undefined,
        "late parent acceptance cannot publish a refused record"
      );
      assert.strictEqual(
        engine.resolvedOptionFor(record.id, { kind: "held" }),
        undefined,
        "neither disabled nor description properties were staged"
      );
    });

    test("a listed disabled state outranks an explicitly enabled pick", function (assert) {
      const record = { id: "blocked", name: "Blocked" };
      const onChange = sinon.spy();
      const engine = new SelectEngine(
        { options: [selectOption(record, { disabled: true })] },
        { onChange }
      );

      engine.control.select(selectOption(record, { disabled: false }));

      assert.strictEqual(
        onChange.callCount,
        0,
        "an explicit pick-tier false cannot override list-tier true"
      );
    });

    test("re-confirming a held disabled option still resolves the authoritative record and closes", function (assert) {
      const record = { id: "held", name: "Authoritative" };
      const copy = { id: record.id, name: "Pick copy" };
      const disabled = selectOption(copy, { disabled: true });
      const onReconfirm = sinon.spy();
      const requestClose = sinon.spy();
      const onChange = sinon.spy();
      const engine = new SelectEngine(
        {
          options: [record],
          valueRecords: [selectOption(record, { disabled: true })],
          get value() {
            return record.id;
          },
        },
        { onReconfirm, requestClose, onChange }
      );

      engine.control.select(disabled);

      assert.strictEqual(
        onReconfirm.callCount,
        1,
        "disabled is checked after re-confirm"
      );
      assert.strictEqual(
        onReconfirm.firstCall?.args[0],
        record,
        "re-confirm receives the key's authoritative record"
      );
      assert.true(
        onReconfirm.firstCall?.args[1]?.programmatic,
        "re-confirm keeps its programmatic origin"
      );
      assert.strictEqual(
        requestClose.callCount,
        1,
        "single re-confirm still requests close"
      );
      assert.strictEqual(
        onChange.callCount,
        0,
        "re-confirm is never an addition"
      );
      assert.strictEqual(
        engine.value,
        record.id,
        "re-confirm keeps the held value"
      );
    });

    test("a held disabled option can be toggled off and explicitly deselected", function (assert) {
      const record = { id: "held", name: "Held" };
      const disabled = selectOption(record, { disabled: true });
      const state = trackedObject({ value: [record.id] });
      const onChange = sinon.spy((value) => (state.value = value));
      const engine = new SelectEngine(
        {
          multiple: true,
          options: [disabled],
          get value() {
            return state.value;
          },
        },
        { onChange }
      );

      engine.toggle(disabled);
      assert.deepEqual(
        state.value,
        [],
        "toggle deselects before checking disabled additions"
      );
      state.value = [record.id];
      engine.control.deselect(disabled);
      assert.deepEqual(
        state.value,
        [],
        "explicit deselection also remains available"
      );
      assert.strictEqual(
        onChange.callCount,
        2,
        "each removal emits exactly once"
      );
    });

    test("merged refusals consume neither batch capacity nor duplicate counts", function (assert) {
      const blocked = { id: 1, name: "Blocked" };
      const a = { id: 2, name: "A" };
      const b = { id: 3, name: "B" };
      const c = { id: 4, name: "C" };
      const onChange = sinon.spy();
      const engine = new SelectEngine(
        {
          multiple: true,
          maximum: 2,
          options: [selectOption(blocked, { disabled: true }), a, b, c],
        },
        { onChange }
      );

      engine.control.selectMany([blocked, { ...blocked, id: "1" }, a, b, c]);

      assert.deepEqual(
        onChange.firstCall?.args[0],
        [2, 3],
        "refused inputs leave both slots for later eligible inputs"
      );
      assert.deepEqual(
        onChange.firstCall?.args[1],
        [a, b],
        "only accepted records reach the payload"
      );
      assert.deepEqual(
        onChange.firstCall?.args[2]?.origin?.bulk,
        { added: 2, held: 0, limit: 1 },
        "refused duplicates count as neither held nor capped inputs"
      );
      assert.strictEqual(onChange.callCount, 1, "the batch emits once");
    });

    test("refused wrappers and actions do not reserve their key against a later eligible batch input", function (assert) {
      const a = { id: 1, name: "A" };
      const b = { id: 2, name: "B" };
      const c = { id: 3, name: "C" };
      const onSelect = sinon.spy();
      const onChange = sinon.spy();
      const engine = new SelectEngine(
        { multiple: true, maximum: 2 },
        { onChange }
      );

      engine.control.selectMany([
        selectOption(a, { disabled: true }),
        selectOption(a, { onSelect }),
        a,
        { ...a, id: "1" },
        b,
        c,
      ]);

      assert.deepEqual(
        onChange.firstCall?.args[0],
        [1, 2],
        "the later bare record is eligible after refused same-key inputs"
      );
      assert.deepEqual(
        onChange.firstCall?.args[1],
        [a, b],
        "accepted records keep their identity and order"
      );
      assert.deepEqual(
        onChange.firstCall?.args[2]?.origin?.bulk,
        { added: 2, held: 1, limit: 1 },
        "only an accepted duplicate and an eligible excess input count"
      );
      assert.strictEqual(
        onSelect.callCount,
        0,
        "selectMany never activates action options"
      );
    });

    test("engine.activate retains the existing action activation rule", function (assert) {
      const onSelect = sinon.spy();
      const onChange = sinon.spy();
      const engine = new SelectEngine({}, { onChange });
      const record = { id: "action", name: "Action" };
      const option = selectOption(record, { disabled: true, onSelect });

      engine.activate(option);

      assert.strictEqual(
        onSelect.callCount,
        1,
        "engine activation still runs an action's callback even with disabled settings"
      );
      assert.strictEqual(
        onSelect.firstCall?.args[0],
        engine.control,
        "the callback receives the live control"
      );
      assert.strictEqual(
        onSelect.firstCall?.args[1],
        record,
        "the callback receives its bound record"
      );
      assert.strictEqual(onChange.callCount, 0, "actions never become values");
    });

    test("a matching resolver answer refuses a bare pick", async function (assert) {
      const record = { id: "answer", name: "Resolved disabled" };
      const onChange = sinon.spy();
      const engine = new SelectEngine(
        {
          options: [],
          resolveValue: () => selectOption(record, { disabled: true }),
        },
        { onChange }
      );
      await engine.resolveSelection(record.id);

      engine.control.select(record);

      assert.strictEqual(
        onChange.callCount,
        0,
        "the matching answer contributes disabled to a bare pick"
      );
      assert.strictEqual(
        engine.value,
        null,
        "the answer is known but never picked"
      );
    });

    test("pick settings outrank a matching resolver answer", async function (assert) {
      const record = { id: "answer", name: "Resolved disabled" };
      const onChange = sinon.spy();
      const engine = new SelectEngine(
        {
          options: [],
          resolveValue: () => selectOption(record, { disabled: true }),
        },
        { onChange }
      );
      await engine.resolveSelection(record.id);

      engine.control.select(selectOption(record, { disabled: false }));

      assert.strictEqual(
        onChange.firstCall?.args[0],
        record.id,
        "explicit pick-tier false outranks answer-tier true"
      );
      assert.strictEqual(
        onChange.firstCall?.args[1],
        record,
        "the enabled pick still emits the resolved record"
      );
    });

    test("held pick state survives source removal without blocking re-confirm or deselection", function (assert) {
      const record = { id: "held", name: "Held" };
      const state = trackedObject({
        value: null,
        options: [selectOption(record, { disabled: false })],
      });
      const onChange = sinon.spy((value) => (state.value = value));
      const onReconfirm = sinon.spy();
      const engine = new SelectEngine(
        {
          options: () => state.options,
          get value() {
            return state.value;
          },
        },
        { onChange, onReconfirm }
      );

      engine.control.select(selectOption(record, { disabled: true }));
      assert.strictEqual(
        state.value,
        record.id,
        "the explicit enabled list permits the lower-tier disabled pick"
      );
      state.options = [];
      assert.true(
        engine.heldOption(record).disabled,
        "removing the list reveals the accepted pick's disabled state"
      );

      engine.control.select(record);
      assert.strictEqual(
        onReconfirm.callCount,
        1,
        "merged held-pick disabled state does not block re-confirm"
      );
      assert.strictEqual(
        onReconfirm.firstCall?.args[0],
        record,
        "re-confirm keeps the accepted record"
      );
      engine.control.deselect(record);
      assert.strictEqual(
        state.value,
        null,
        "a disabled held pick can still be deselected"
      );
      assert.strictEqual(
        onChange.callCount,
        2,
        "only the initial enabled addition and the removal emit"
      );
    });

    for (const mode of ["disables a listed row", "adds a disabled row"]) {
      test(`control.select refuses a row a content step ${mode}`, function (assert) {
        const blocked = { id: "blocked", name: "Blocked" };
        const enabled = { id: "enabled", name: "Enabled" };
        const disables = mode === "disables a listed row";
        customize((spec) =>
          spec.content((options) =>
            disables
              ? options.map((option) =>
                  option.record.id === blocked.id
                    ? option.with({ disabled: true })
                    : option
                )
              : [...options, selectOption(blocked, { disabled: true })]
          )
        );

        const state = trackedObject({ value: null });
        const onChange = sinon.spy((value) => (state.value = value));
        const engine = new SelectEngine(
          {
            options: disables ? [blocked, enabled] : [enabled],
            get value() {
              return state.value;
            },
          },
          { onChange }
        );
        const rows = engine.buildRows(engine.loadOptions());
        assert.true(
          rows.find((row) => row.value === blocked.id)?.flags.disabled,
          "the built list shows the content step's row disabled"
        );

        engine.control.select(blocked);
        assert.strictEqual(
          onChange.callCount,
          0,
          "a pick of the displayed disabled key emits nothing"
        );
        assert.strictEqual(state.value, null, "the caller's value stays empty");

        engine.control.select(enabled);
        assert.strictEqual(
          onChange.callCount,
          1,
          "the same API still permits the enabled row"
        );
        assert.strictEqual(
          state.value,
          enabled.id,
          "the caller accepts only the enabled key"
        );
      });
    }

    test("a held key omitted by the last build cannot enable an immediate pick after deselection", function (assert) {
      const a = { id: "a", name: "A" };
      const b = { id: "b", name: "B" };
      const state = trackedObject({ value: [a.id] });
      const onChange = sinon.spy((value) => (state.value = value));
      const engine = new SelectEngine(
        {
          multiple: true,
          options: [a, b],
          get value() {
            return state.value;
          },
        },
        { onChange }
      );
      const firstRows = engine.buildRows([
        selectOption(a, { disabled: false }),
      ]);
      assert.deepEqual(
        firstRows.map((row) => row.value),
        [a.id],
        "the first build shows the held A"
      );
      assert.false(firstRows[0].flags.disabled, "A's first row is enabled");

      const lastRows = engine.buildRows([selectOption(b, { disabled: false })]);
      assert.deepEqual(
        lastRows.map((row) => row.value),
        [b.id],
        "the last build shows only B while A remains held"
      );

      engine.control.deselect(a);
      engine.control.select(selectOption(a, { disabled: true }));

      assert.strictEqual(
        onChange.callCount,
        1,
        "only deselection emits; A's omitted row cannot enable the immediate disabled pick"
      );
      assert.deepEqual(state.value, [], "A stays deselected");
      assert.deepEqual(
        onChange.firstCall?.args[0],
        [],
        "the emitted change removes A"
      );

      engine.control.select(selectOption(b, { disabled: true }));

      assert.deepEqual(
        state.value,
        [b.id],
        "B's enabled row from the last build still outranks its disabled pick input"
      );
      assert.strictEqual(
        onChange.callCount,
        2,
        "only removal and B's addition emit"
      );
    });
  }
);
