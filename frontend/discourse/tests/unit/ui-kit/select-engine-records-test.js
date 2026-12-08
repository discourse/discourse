import { createCache, getValue } from "@glimmer/tracking/primitives/cache";
import { trackedArray, trackedObject } from "@ember/reactive/collections";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import { setupLegacyBridgeCallbacks } from "discourse/tests/helpers/legacy-bridge-helpers";
import { mergeArgs } from "discourse/tests/helpers/select-engine-args";
import SelectEngine, {
  selectOption,
} from "discourse/ui-kit/select/select-engine";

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

module("Unit | ui-kit | SelectEngine | records", function (hooks) {
  setupTest(hooks);

  for (const form of ["array", "record", "getter", "builder"]) {
    test(`gives ${form} valueRecords authority over local records and view copies`, function (assert) {
      const provided = { id: "held", name: "Provided" };
      const listed = { id: provided.id, name: "Listed", detail: "Full record" };
      const copy = { ...listed, name: "View copy" };
      const sources = {
        array: { valueRecords: [provided] },
        record: { valueRecords: provided },
        getter: {
          get valueRecords() {
            return [provided];
          },
        },
        builder: { valueRecords: () => [provided] },
      };
      const resolveValue = sinon.spy();
      const engine = new SelectEngine(
        mergeArgs(sources[form], {
          get value() {
            return provided.id;
          },
          options: [listed],
          extraOptions: () => [{ ...listed, name: "Extra" }],
          resolveValue,
        })
      );

      assertRecord(assert, engine, provided, copy);
      assert.false(
        resolveValue.called,
        "an authoritative record needs no resolve"
      );
    });
  }

  for (const origin of ["resolver", "pick"]) {
    test(`lets a full local record replace an earlier ${origin} on every surface`, async function (assert) {
      const thin = { id: "held", name: "Thin" };
      const full = { ...thin, name: "Full", detail: "Locally available" };
      const state = trackedObject({ rows: [], value: null });
      const resolveValue = sinon.spy(() => thin);
      const engine = new SelectEngine(
        {
          options: () => state.rows,
          get value() {
            return state.value;
          },
          resolveValue,
        },
        { onChange: (value) => (state.value = value) }
      );
      if (origin === "pick") {
        engine.select(thin);
      } else {
        state.value = thin.id;
        await engine.resolveSelection(thin.id);
      }
      assert.strictEqual(
        engine.resolveSingleSync(thin.id),
        thin,
        "the earlier sighting initially answers"
      );

      state.rows = [full];
      await engine.loadOptions(engine.loadContext);

      assertRecord(assert, engine, full, thin);
      assert.strictEqual(
        resolveValue.callCount,
        origin === "resolver" ? 1 : 0,
        "the local arrival requires no new resolver call"
      );
    });
  }

  test("ranks local records above at-rest extras and extras above sightings", async function (assert) {
    const answer = { id: "held", name: "Answer" };
    const extra = { id: answer.id, name: "All" };
    const local = { id: answer.id, name: "Local" };
    const state = trackedObject({ rows: [], extras: [] });
    const engine = new SelectEngine({
      get value() {
        return answer.id;
      },
      options: () => state.rows,
      extraOptions: () => state.extras,
      resolveValue: () => answer,
    });
    assert.strictEqual(
      await engine.resolveSelection(answer.id),
      answer,
      "the resolver establishes the lowest real rung"
    );

    state.extras = [extra];
    assertRecord(assert, engine, extra, answer);
    state.rows = [local];
    assertRecord(assert, engine, local, extra);
    state.rows = [];
    assertRecord(assert, engine, extra, local);
  });

  test("resolves an extra-only held key at an empty filter without a resolver", function (assert) {
    const all = { id: "all", name: "All" };
    const queryOnly = { id: all.id, name: "Query extra" };
    const resolveValue = sinon.spy();
    const extraOptions = sinon.spy((snapshot) =>
      snapshot.filter === "" ? [all] : [queryOnly]
    );
    const engine = new SelectEngine({
      get value() {
        return all.id;
      },
      options: [],
      extraOptions,
      resolveValue,
    });
    engine.setFilter("query");

    assertRecord(assert, engine, all, queryOnly);
    assert.true(
      extraOptions.args.some(([snapshot]) => snapshot.filter === ""),
      "the extras lookup evaluates an at-rest snapshot despite the live query"
    );
    assert.false(resolveValue.called, "the extra-only held key never resolves");
  });

  test("remembers pages that landed before their keys became held", async function (assert) {
    const first = { id: "first", name: "First page" };
    const later = { id: "later", name: "Later page" };
    const state = trackedObject({ value: null });
    const resolveValue = sinon.spy();
    const engine = new SelectEngine({
      get value() {
        return state.value;
      },
      load: (_filter, { page }) => ({
        options: page === 1 ? [first] : [later],
        hasMore: page === 1,
      }),
      resolveValue,
    });
    await engine.loadOptions(engine.loadContext);
    assert.true(engine.revealMore(), "the later page is requested");
    await engine.loadOptions(engine.loadContext);

    for (const record of [first, later]) {
      state.value = record.id;
      assertRecord(assert, engine, record);
    }
    assert.false(
      resolveValue.called,
      "every accepted row is known before a pick"
    );
  });

  test("lets a later accepted page replace a resolver answer", async function (assert) {
    const answer = { id: "held", name: "Resolver answer" };
    const page = { id: answer.id, name: "Later page", detail: "Full" };
    const resolveValue = sinon.spy(() => Promise.resolve(answer));
    const engine = new SelectEngine({
      get value() {
        return answer.id;
      },
      load: () => [page],
      resolveValue,
    });
    assert.strictEqual(
      await engine.resolveSelection(answer.id),
      answer,
      "the answer arrives before the page"
    );
    await engine.loadOptions(engine.loadContext);

    assertRecord(assert, engine, page, answer);
    assert.strictEqual(
      resolveValue.callCount,
      1,
      "the page needs no re-resolve"
    );
  });

  test("accepts newer picks and pages but ignores duplicate rows within a query", async function (assert) {
    const first = { id: "held", name: "First page" };
    const pick = { id: first.id, name: "Accepted pick" };
    const duplicate = { id: first.id, name: "Dropped duplicate" };
    const fresh = { id: first.id, name: "New query page" };
    const other = { id: "other", name: "Unique second-page row" };
    const state = trackedObject({ value: null });
    const engine = new SelectEngine(
      {
        get value() {
          return state.value;
        },
        load: (filter, { page }) => ({
          options: filter ? [fresh] : [first],
          hasMore: page === 1,
          ...(page === 2 && { options: [duplicate, other] }),
        }),
        resolveValue: () => undefined,
      },
      { onChange: (value) => (state.value = value) }
    );
    await engine.loadOptions(engine.loadContext);
    engine.select(pick);
    assertRecord(assert, engine, pick, first);

    assert.true(engine.revealMore(), "the overlapping page is requested");
    await engine.loadOptions(engine.loadContext);
    assertRecord(assert, engine, pick, duplicate);
    assertRecord(assert, engine, other);

    engine.setFilter("fresh query");
    assert.strictEqual(
      engine.resolveSingleSync(first.id),
      pick,
      "the held sighting survives the query reset"
    );
    await engine.loadOptions(engine.loadContext);
    assertRecord(assert, engine, fresh, pick);
  });

  for (const reset of ["filter", "reload"]) {
    test(`prunes non-held sightings on ${reset} while retaining held sightings`, async function (assert) {
      const held = { id: "held", name: "Held page row" };
      const unheld = { id: "unheld", name: "Unheld page row" };
      const unheldAnswer = {
        id: "unheld-answer",
        name: "Unheld resolver answer",
      };
      const state = trackedObject({ rows: [held, unheld] });
      const engine = new SelectEngine({
        get value() {
          return held.id;
        },
        load: () => state.rows,
        resolveValue: (value) =>
          value === unheldAnswer.id ? unheldAnswer : undefined,
      });
      await engine.loadOptions(engine.loadContext);
      assert.strictEqual(
        engine.resolveSingleSync(unheld.id),
        unheld,
        "the unheld row is initially known"
      );
      assert.strictEqual(
        await engine.resolveSelection(unheldAnswer.id),
        unheldAnswer,
        "a resolver also supplies a non-held sighting before the reset"
      );
      state.rows = [];
      if (reset === "filter") {
        engine.setFilter("empty query");
      } else {
        engine.reload();
      }

      for (const record of [unheld, unheldAnswer]) {
        assert.strictEqual(
          engine.resolveSingleSync(record.id),
          undefined,
          "the reset immediately prunes each non-held sighting"
        );
      }
      await engine.loadOptions(engine.loadContext);
      assertRecord(assert, engine, held);
      for (const record of [unheld, unheldAnswer]) {
        assert.strictEqual(
          engine.resolveSingleSync(record.id),
          undefined,
          "an empty replacement page does not revive a non-held sighting"
        );
      }
    });
  }

  test("uses a view's input only as the floor and a legacy copy never replaces a known record", function (assert) {
    const record = { id: "known", name: "Original", detail: "Full" };
    const copy = { ...record, name: "Legacy copy" };
    const onlyInView = { id: "view-only", name: "Content-step record" };
    const engine = new SelectEngine({ options: [record] });

    assertRecord(assert, engine, record, copy);
    for (const kind of ["list", "held"]) {
      assert.strictEqual(
        engine.resolvedOptionFor(onlyInView.id, { kind, input: onlyInView })
          ?.record,
        onlyInView,
        `the ${kind} input supplies an otherwise unknown record`
      );
    }
    assert.strictEqual(
      engine.resolveSingleSync(onlyInView.id),
      undefined,
      "reading the view never publishes a sighting"
    );
    assert.strictEqual(
      engine.resolvedOptionFor("absent", { kind: "held" }),
      undefined,
      "an unknown key without an input has no resolved option before resolution"
    );
    const fallback = engine.resolveSelection(onlyInView.id);
    assert.strictEqual(
      engine.resolvedOptionFor(onlyInView.id, {
        kind: "list",
        input: onlyInView,
      })?.record,
      onlyInView,
      "a cached fallback never outranks a real view input"
    );
    assert.strictEqual(
      engine.resolveSingleSync(onlyInView.id),
      fallback,
      "the view's floor remains scoped to its request"
    );
  });

  for (const origin of ["local", "extra", "page", "pick"]) {
    test(`replaces a cached fallback with a later ${origin} record`, async function (assert) {
      const real = { id: "missing", name: `Real ${origin} record` };
      const state = trackedObject({ rows: [], extras: [], value: null });
      const resolveValue = sinon.spy(() => undefined);
      const engine = new SelectEngine(
        mergeArgs(
          origin === "page"
            ? { load: () => state.rows }
            : { options: () => state.rows },
          {
            get value() {
              return state.value;
            },
            extraOptions: () => state.extras,
            resolveValue,
          }
        ),
        { onChange: (value) => (state.value = value) }
      );
      const fallback = await engine.resolveSelection(real.id);
      const unresolved = engine.resolvedOptionFor(real.id, { kind: "held" });
      assert.strictEqual(
        unresolved.record,
        fallback,
        "the resolved option holds the fallback"
      );
      assert.true(
        unresolved.unresolved,
        "the fallback resolved option is unresolved"
      );
      assert.strictEqual(
        unresolved.label,
        engine.getSelectionLabel(fallback),
        "the unresolved option uses the engine's fallback name"
      );

      if (origin === "pick") {
        engine.select(real);
      } else if (origin === "extra") {
        state.extras = [real];
      } else {
        state.rows = [real];
        await engine.loadOptions(engine.loadContext);
      }

      assertRecord(assert, engine, real, fallback);
      assert.false(
        engine.resolvedOptionFor(real.id, { kind: "held" }).unresolved,
        "the later real record clears the unresolved option state"
      );
      assert.strictEqual(
        resolveValue.callCount,
        1,
        "there is no resolver retry"
      );
    });
  }

  test("reload evicts fallbacks while preserving held real sightings and their properties", async function (assert) {
    const answer = { id: "answer", name: "Resolved" };
    const page = { id: "page", name: "Paged" };
    const pick = { id: "pick", name: "Picked" };
    const missing = "missing";
    const answerSettings = { description: "Answer description" };
    const pickSettings = { description: "Pick description" };
    const state = trackedObject({
      value: [answer.id, page.id, missing],
      rows: [page],
    });
    const resolveValue = sinon.spy((value) =>
      value === answer.id ? selectOption(answer, answerSettings) : undefined
    );
    const engine = new SelectEngine(
      {
        multiple: true,
        get value() {
          return state.value;
        },
        load: () => state.rows,
        resolveValue,
      },
      { onChange: (value) => (state.value = value) }
    );
    await engine.loadOptions(engine.loadContext);
    const before = await engine.resolveSelection(state.value);
    const fallback = before.find((record) => record.id === missing);
    engine.select(selectOption(pick, pickSettings));
    state.rows = [];
    engine.reload();

    for (const record of [answer, page, pick]) {
      assert.strictEqual(
        engine.resolveSingleSync(record.id),
        record,
        "a held real sighting survives reload"
      );
      assert.strictEqual(
        engine.resolvedOptionFor(record.id, { kind: "held" })?.record,
        record,
        "the held resolved option retains that same record"
      );
    }
    for (const [record, settings] of [
      [answer, answerSettings],
      [pick, pickSettings],
    ]) {
      assert.strictEqual(
        engine.resolvedOptionFor(record.id, { kind: "held" }).description,
        settings.description,
        "reload preserves real outcome properties"
      );
    }
    assert.strictEqual(
      engine.resolveSingleSync(missing),
      undefined,
      "reload evicts the fallback"
    );
    const callsBeforeRetry = resolveValue.callCount;
    const after = await engine.resolveSelection(state.value);
    for (const record of [answer, page, pick]) {
      assert.strictEqual(
        after[state.value.indexOf(record.id)],
        record,
        "the awaited selection retains each real held record's identity"
      );
    }
    assert.notStrictEqual(
      after[2],
      fallback,
      "the missing key gets a fresh fallback"
    );
    assert.strictEqual(
      resolveValue.callCount,
      callsBeforeRetry + 1,
      "only the evicted fallback is retried"
    );
  });

  test("merges view properties above valueRecords above a held pick above a matching answer", async function (assert) {
    const answer = { id: "held", name: "Answer" };
    const picked = { id: answer.id, name: "Pick" };
    const provided = { id: answer.id, name: "Provided" };
    const viewRecord = { id: answer.id, name: "View" };
    const answerSettings = {
      description: "Answer description",
      disabled: true,
    };
    const pickSettings = { description: "Pick description" };
    const providedSettings = { description: "Provided description" };
    const viewSettings = { description: "View description" };
    const gate = deferred();
    const state = trackedObject({ value: null, records: [] });
    const engine = new SelectEngine(
      {
        options: [],
        get value() {
          return state.value;
        },
        get valueRecords() {
          return state.records;
        },
        resolveValue: () => gate.promise,
      },
      { onChange: (value) => (state.value = value) }
    );
    const pending = engine.resolveSelection(answer.id);
    engine.select(selectOption(picked, pickSettings));
    gate.resolve(selectOption(answer, answerSettings));
    await pending;

    const held = engine.resolvedOptionFor(answer.id, { kind: "held" });
    assert.strictEqual(
      held.record,
      answer,
      "the later answer is the newest sighting"
    );
    assert.strictEqual(
      held.description,
      pickSettings.description,
      "the held pick wins the property conflict"
    );
    assert.true(
      held.disabled,
      "a silent pick does not erase the matching answer's other property"
    );

    state.records = [selectOption(provided, providedSettings)];
    assert.strictEqual(
      engine.resolvedOptionFor(answer.id, { kind: "held" }).description,
      providedSettings.description,
      "valueRecords settings beat the held pick's settings"
    );
    for (const kind of ["list", "held"]) {
      const item = engine.resolvedOptionFor(answer.id, {
        kind,
        input: selectOption(viewRecord, viewSettings),
      });
      assert.strictEqual(
        item.record,
        provided,
        "properties never replace the authoritative record"
      );
      assert.strictEqual(
        item.description,
        viewSettings.description,
        "the requesting view wins the property conflict"
      );
      assert.false(
        item.disabled,
        "a displaced answer no longer contributes settings"
      );
    }
  });

  for (const timing of ["synchronous", "asynchronous"]) {
    test(`retains ${timing} answer settings only while the answer owns the record`, async function (assert) {
      const answer = { id: "held", name: "Answer" };
      const local = {
        id: answer.id,
        name: "Local",
        detail: "Derived description",
      };
      const settings = { description: "Resolver description" };
      const state = trackedObject({ rows: [] });
      const option = selectOption(answer, settings);
      const engine = new SelectEngine({
        get value() {
          return answer.id;
        },
        options: () => state.rows,
        descriptionField: "detail",
        resolveValue: () =>
          timing === "asynchronous" ? Promise.resolve(option) : option,
      });
      await engine.resolveSelection(answer.id);
      assert.strictEqual(
        engine.resolvedOptionFor(answer.id, { kind: "held" }).description,
        settings.description,
        "a matching answer's explicit description is visible"
      );

      state.rows = [local];
      const item = engine.resolvedOptionFor(answer.id, { kind: "held" });
      assert.strictEqual(item.record, local, "the local record takes the key");
      assert.strictEqual(
        item.description,
        local.detail,
        "the displaced answer's description stops contributing"
      );
    });
  }

  test("page sightings never invalidate or abort a pending tracked selection", async function (assert) {
    const page = { id: "held", name: "Page while pending" };
    const answer = { id: page.id, name: "Later answer" };
    const gate = deferred();
    let requestSignal;
    let recomputes = 0;
    const engine = new SelectEngine({
      get value() {
        return page.id;
      },
      load: () => [page],
      resolveValue: (_value, { signal }) => {
        requestSignal = signal;
        return gate.promise;
      },
    });
    const selection = createCache(() => {
      recomputes++;
      return engine.resolveSelection(page.id);
    });
    const pending = getValue(selection);
    assert.true(
      pending instanceof Promise,
      "the tracked selection starts pending"
    );
    await engine.loadOptions(engine.loadContext);
    assert.strictEqual(
      getValue(selection),
      pending,
      "a page arrival leaves the async computation intact"
    );
    assert.strictEqual(recomputes, 1, "the page causes no recomputation");
    assert.false(requestSignal.aborted, "the in-flight resolver remains alive");
    gate.resolve(answer);

    assert.strictEqual(
      await pending,
      answer,
      "the later answer becomes the newest sighting"
    );
    assert.strictEqual(
      getValue(selection),
      pending,
      "settling a sighting also leaves async data intact"
    );
    assert.strictEqual(
      recomputes,
      1,
      "answer publication does not rerun async data"
    );
    assertRecord(assert, engine, answer, page);
  });

  test("pending batches ignore page invalidation and re-read refreshed real records and fallbacks at settlement", async function (assert) {
    const known = { id: "known", name: "Earlier answer" };
    const fresh = { id: known.id, name: "Refreshed by page" };
    const formerlyMissing = { id: "missing", name: "Page replaces fallback" };
    const pendingPage = { id: "pending", name: "Page while resolving" };
    const answer = { id: pendingPage.id, name: "Last answer" };
    const gate = deferred();
    const values = [known.id, formerlyMissing.id, pendingPage.id];
    const engine = new SelectEngine({
      multiple: true,
      get value() {
        return values;
      },
      load: () => [fresh, formerlyMissing, pendingPage],
      resolveValue: (value) => {
        if (value === known.id) {
          return known;
        }
        return value === pendingPage.id ? gate.promise : undefined;
      },
    });
    await engine.resolveSelection(values.slice(0, 2));
    let recomputes = 0;
    const selection = createCache(() => {
      recomputes++;
      return engine.resolveSelection(values);
    });
    const pending = getValue(selection);
    await engine.loadOptions(engine.loadContext);
    assert.strictEqual(
      getValue(selection),
      pending,
      "neither a fallback replacement nor a real refresh invalidates async data"
    );
    assert.strictEqual(
      recomputes,
      1,
      "the whole batch stays in one computation"
    );
    gate.resolve(answer);

    const result = await pending;
    for (const [index, record] of [fresh, formerlyMissing, answer].entries()) {
      assert.strictEqual(
        result[index],
        record,
        "settlement re-reads each key instead of captured records"
      );
    }
  });

  for (const surface of ["resolveSingleSync", "resolvedOptionFor"]) {
    for (const arrival of ["page", "answer"]) {
      test(`tracks ${arrival} sightings outside async data through ${surface}`, async function (assert) {
        const record = { id: "held", name: `Arriving ${arrival}` };
        const gate = deferred();
        const engine = new SelectEngine({
          get value() {
            return record.id;
          },
          load: () => [record],
          resolveValue: () => gate.promise,
        });
        let recomputes = 0;
        const lookup = createCache(() => {
          recomputes++;
          return surface === "resolveSingleSync"
            ? engine.resolveSingleSync(record.id)
            : engine.resolvedOptionFor(record.id, { kind: "held" })?.record;
        });
        assert.strictEqual(
          getValue(lookup),
          undefined,
          "the synchronous surface initially has no record"
        );
        if (arrival === "page") {
          await engine.loadOptions(engine.loadContext);
        } else {
          const pending = engine.resolveSelection(record.id);
          gate.resolve(record);
          await pending;
        }

        assert.strictEqual(
          getValue(lookup),
          record,
          "the sighting invalidates the synchronous surface"
        );
        assert.strictEqual(
          recomputes,
          2,
          "the cached lookup recomputes after the arrival"
        );
      });
    }
  }

  for (const form of ["getter", "builder"]) {
    test(`tracks ${form} valueRecords arriving during a pending resolve`, async function (assert) {
      const provided = { id: "held", name: "Authoritative arrival" };
      const answer = { id: provided.id, name: "Later resolver answer" };
      const gate = deferred();
      const state = trackedObject({ records: [] });
      const engine = new SelectEngine(
        mergeArgs(
          {
            get value() {
              return provided.id;
            },
          },
          form === "getter"
            ? {
                get valueRecords() {
                  return state.records;
                },
              }
            : { valueRecords: () => state.records },
          { resolveValue: () => gate.promise }
        )
      );
      let recomputes = 0;
      const selection = createCache(() => {
        recomputes++;
        return engine.resolveSelection(provided.id);
      });
      const pending = getValue(selection);
      assert.true(pending instanceof Promise, "the held record starts pending");
      state.records = [provided];
      assert.strictEqual(
        getValue(selection),
        provided,
        "the authoritative arrival releases the pending state synchronously"
      );
      assert.strictEqual(
        recomputes,
        2,
        "valueRecords stays tracked inside async data"
      );
      gate.resolve(answer);
      assert.strictEqual(
        await pending,
        provided,
        "even the original pending resolve returns the authoritative record"
      );
      assertRecord(assert, engine, provided, answer);
    });
  }

  for (const multiple of [false, true]) {
    test(`re-reads local records when an async ${multiple ? "batch" : "single"} answer settles`, async function (assert) {
      const answer = { id: "held", name: "Answer" };
      const local = { id: answer.id, name: "Local arrival" };
      const other = { id: "other", name: "Already known" };
      const state = trackedObject({ rows: [other] });
      const gate = deferred();
      const value = multiple ? [other.id, answer.id] : answer.id;
      const engine = new SelectEngine({
        multiple,
        get value() {
          return value;
        },
        options: () => state.rows,
        resolveValue: () => gate.promise,
      });
      const pending = engine.resolveSelection(value);
      state.rows = [other, local];
      gate.resolve(answer);
      const result = await pending;

      const records = multiple ? result : [result];
      const expected = multiple ? [other, local] : [local];
      for (const [index, record] of expected.entries()) {
        assert.strictEqual(
          records[index],
          record,
          "the original pending call returns the current record for each key"
        );
      }
      assert.strictEqual(
        engine.resolveSingleSync(local.id),
        local,
        "the synchronous lookup agrees after settlement"
      );
    });
  }

  module("answers, aborts and keys edited in place", function () {
    test("typing never re-runs a pending tracked selection", async function (assert) {
      const gate = deferred();
      let recomputes = 0;
      const engine = new SelectEngine({
        value: 7,
        load: () => [],
        extraOptions: () => [],
        resolveValue: () => gate.promise,
      });
      const selection = createCache(() => {
        recomputes++;
        return engine.resolveSelection(7);
      });
      const pending = getValue(selection);
      engine.setFilter("a");
      assert.strictEqual(
        getValue(selection),
        pending,
        "the pending selection is still the same computation"
      );
      assert.strictEqual(recomputes, 1, "typing causes no recomputation");
      gate.resolve({ id: 7, name: "Seven" });
      await pending;
    });

    test("a held record moved to a new key survives a reset and a write to its old key", async function (assert) {
      const moving = { id: 1, name: "Moving" };
      const newcomer = { id: 1, name: "Newcomer" };
      const engine = new SelectEngine({
        value: 2,
        load: () => [moving],
        resolveValue: (value) => (value === 1 ? newcomer : undefined),
      });
      await engine.loadOptions(engine.loadContext);
      moving.id = 2;
      assert.strictEqual(
        engine.resolveSingleSync(2),
        moving,
        "the moved record answers for its new key"
      );

      engine.setFilter("query");
      assert.strictEqual(
        engine.resolveSingleSync(2),
        moving,
        "a reset keeps the record its held key now names"
      );

      await engine.resolveSelection(1);
      assert.strictEqual(
        engine.resolveSingleSync(1),
        newcomer,
        "the old key takes the new record"
      );
      assert.strictEqual(
        engine.resolveSingleSync(2),
        moving,
        "the moved record still answers for its new key"
      );
    });

    test("an aborted answer contributes no properties", async function (assert) {
      const provided = { id: "held", name: "Provided" };
      const gate = deferred();
      const state = trackedObject({ records: [] });
      const engine = new SelectEngine({
        get value() {
          return provided.id;
        },
        get valueRecords() {
          return state.records;
        },
        resolveValue: () => gate.promise,
      });
      const controller = new AbortController();
      const pending = engine.resolveSelection(provided.id, {
        signal: controller.signal,
      });
      controller.abort();
      gate.resolve(
        selectOption(provided, { description: "Aborted", disabled: true })
      );
      await Promise.resolve(pending).catch(() => {});
      await new Promise((resolve) => setTimeout(resolve, 0));

      state.records = [provided];
      const item = engine.resolvedOptionFor(provided.id, { kind: "held" });
      assert.strictEqual(item.record, provided, "valueRecords owns the key");
      assert.strictEqual(
        item.description,
        undefined,
        "the aborted answer's description never shows"
      );
      assert.false(item.disabled, "the aborted answer's state never shows");
    });

    test("an aborted answer never lends its settings to a retry", async function (assert) {
      const record = { id: "r", name: "R" };
      const gates = [deferred(), deferred()];
      let calls = 0;
      const engine = new SelectEngine({
        value: null,
        options: [],
        resolveValue: () => gates[calls++].promise,
      });
      const controller = new AbortController();
      const first = engine.resolveSelection("r", { signal: controller.signal });
      controller.abort();
      const second = engine.resolveSelection("r");
      gates[1].resolve(selectOption(record, { description: "Retry" }));
      gates[0].resolve(
        selectOption(record, { description: "Aborted", disabled: true })
      );
      await second;
      await Promise.resolve(first).catch(() => {});
      await new Promise((resolve) => setTimeout(resolve, 0));

      const item = engine.resolvedOptionFor("r", { kind: "held" });
      assert.strictEqual(item.record, record, "the retry owns the key");
      assert.strictEqual(
        item.description,
        "Retry",
        "only the accepted answer's description shows"
      );
      assert.false(item.disabled, "the aborted answer's state never shows");
    });

    test("a record moved onto a stale slot's key keeps answering for it", async function (assert) {
      const first = { id: 1, name: "First" };
      const second = { id: 2, name: "Second" };
      const newcomer = { id: 1, name: "Newcomer" };
      const engine = new SelectEngine({
        value: 2,
        load: () => [first, second],
        resolveValue: () => undefined,
      });
      await engine.loadOptions(engine.loadContext);
      first.id = 2;
      second.id = 3;
      engine.select(newcomer);

      assert.strictEqual(
        engine.resolveSingleSync(2),
        first,
        "the record that now names the key answers for it"
      );
      assert.strictEqual(
        engine.resolveSingleSync(3),
        second,
        "the other moved record answers for its own new key"
      );
    });

    test("a displaced answer's settings never come back with its record", async function (assert) {
      const answer = { id: "k", name: "Answer" };
      const page = { id: "k", name: "Page" };
      const state = trackedObject({ records: [] });
      const engine = new SelectEngine({
        value: null,
        load: () => [page],
        get valueRecords() {
          return state.records;
        },
        resolveValue: () =>
          selectOption(answer, { description: "Old", disabled: true }),
      });
      await engine.resolveSelection("k");
      await engine.loadOptions(engine.loadContext);
      engine.setFilter("query");
      state.records = [answer];

      const item = engine.resolvedOptionFor("k", { kind: "held" });
      assert.strictEqual(item.record, answer, "valueRecords brings it back");
      assert.strictEqual(
        item.description,
        undefined,
        "the displaced answer's description stays gone"
      );
      assert.false(item.disabled, "the displaced answer's state stays gone");
    });

    test("a reset forgets a record moved off the held key", async function (assert) {
      const moving = { id: 1, name: "Moving" };
      const engine = new SelectEngine({
        value: 1,
        load: () => [moving],
        resolveValue: () => undefined,
      });
      await engine.loadOptions(engine.loadContext);
      moving.id = 2;
      engine.setFilter("query");

      assert.strictEqual(
        engine.resolveSingleSync(2),
        undefined,
        "the unheld key the record moved to is forgotten"
      );
    });

    test("a bare accepted answer clears an earlier answer's settings", async function (assert) {
      const record = { id: "k", name: "K" };
      let answer = selectOption(record, { description: "Old", disabled: true });
      const engine = new SelectEngine({
        value: null,
        options: [],
        resolveValue: () => answer,
      });
      await engine.resolveSelection("k");
      record.id = "other";
      answer = record;
      const pending = engine.resolveSelection("k");
      record.id = "k";
      await pending;

      const item = engine.resolvedOptionFor("k", { kind: "held" });
      assert.strictEqual(item.record, record, "the record answers for its key");
      assert.strictEqual(
        item.description,
        undefined,
        "the bare answer leaves no description"
      );
      assert.false(item.disabled, "the bare answer leaves no state");
    });

    test("a load-only select holding an extra-only value needs no resolver argument", async function (assert) {
      const all = { id: "all", name: "All" };
      const engine = new SelectEngine({
        value: "all",
        load: () => [],
        extraOptions: () => [all],
      });
      assert.strictEqual(
        engine.resolveSelection("all"),
        all,
        "the at-rest extra resolves the held value"
      );
    });
  });
});

module("Unit | ui-kit | SelectEngine | staged picks", function (hooks) {
  setupTest(hooks);

  let withPluginApi;

  hooks.before(async function () {
    ({ withPluginApi } = await import("discourse/lib/plugin-api"));
  });

  function customize(setup) {
    withPluginApi((api) => {
      api.registerValueTransformer(
        "select-customizations",
        ({ value: selects }) => selects.forAll(setup)
      );
    });
  }

  function assertHeldPick(assert, engine, record, description) {
    assert.strictEqual(
      engine.resolveSingleSync(record.id),
      record,
      "the synchronous surface returns the accepted record"
    );
    const item = engine.resolvedOptionFor(String(record.id), { kind: "held" });
    assert.strictEqual(
      item?.record,
      record,
      "the held resolved option shares the record"
    );
    assert.strictEqual(
      item?.description,
      description,
      "the held resolved option keeps this emit's input settings"
    );
  }

  async function assertNoPick(assert, engine, record, multiple = false) {
    assert.notStrictEqual(
      engine.resolveSingleSync(record.id),
      record,
      "the unaccepted record is absent from the synchronous surface"
    );
    const item = engine.resolvedOptionFor(String(record.id), { kind: "held" });
    assert.notStrictEqual(
      item?.record,
      record,
      "the unaccepted record is absent from the held surface"
    );
    assert.strictEqual(
      item?.description,
      undefined,
      "unaccepted input settings are absent"
    );
    const resolved = await engine.resolveSelection(
      multiple ? [record.id] : record.id
    );
    const result = multiple ? resolved?.[0] : resolved;
    assert.notStrictEqual(
      result,
      record,
      "selection resolution cannot retrieve the unaccepted record"
    );
    assert.true(
      engine.isUnresolvedRecord(result),
      "an unknown key resolves to a fallback, not a leaked pick"
    );
  }

  test("payloads reach middleware without publishing to surfaces", async function (assert) {
    const record = { id: "pending", name: "Pending" };
    const state = trackedObject({ value: null });
    const queued = [];
    customize((spec) =>
      spec.change((next, context) => queued.push({ next, context }))
    );
    const engine = new SelectEngine(
      {
        options: [],
        get value() {
          return state.value;
        },
      },
      {
        onChange: (value, payload) => {
          assert.strictEqual(
            payload,
            record,
            "onChange receives the staged record"
          );
          assert.notStrictEqual(
            engine.resolveSingleSync(record.id),
            record,
            "onChange has not yet applied the controlled value"
          );
          state.value = value;
        },
      }
    );
    engine.select(selectOption(record, { description: "Pending settings" }));

    assert.strictEqual(queued.length, 1, "the change reaches middleware once");
    assert.strictEqual(
      queued[0].context.records,
      record,
      "middleware receives the provisional record"
    );
    await assertNoPick(assert, engine, record);
    queued[0].next();
    assertHeldPick(assert, engine, record, "Pending settings");
    assert.strictEqual(
      await engine.resolveSelection(record.id),
      record,
      "acceptance replaces even a fallback made while middleware was waiting"
    );
  });

  for (const multiple of [false, true]) {
    test(`${multiple ? "batch" : "single"} veto leaves no record or settings`, async function (assert) {
      const record = { id: "vetoed", name: "Vetoed" };
      const state = trackedObject({ value: multiple ? [] : null });
      const onChange = sinon.spy();
      const middleware = sinon.spy();
      customize((spec) => spec.change(middleware));
      const engine = new SelectEngine(
        {
          multiple,
          options: [],
          get value() {
            return state.value;
          },
        },
        { onChange }
      );
      const input = selectOption(record, { description: "Vetoed settings" });
      if (multiple) {
        engine.selectMany([input]);
      } else {
        engine.select(input);
      }

      assert.true(
        middleware.calledOnce,
        "middleware sees the attempted change"
      );
      assert.false(onChange.called, "the veto suppresses the emit");
      await assertNoPick(assert, engine, record, multiple);
      engine.setFilter("reset");
      engine.reload();
      state.value = multiple ? [record.id] : record.id;
      await assertNoPick(assert, engine, record, multiple);
    });
  }

  test("declines leave no trace and do not revoke the update's next write", async function (assert) {
    const first = { id: "first", name: "First declined" };
    const second = { id: "second", name: "Second declined" };
    const state = trackedObject({ value: null });
    const changes = [];
    const engine = new SelectEngine(
      {
        options: [],
        get value() {
          return state.value;
        },
      },
      { onChange: (value, record) => changes.push([value, record]) }
    );
    await engine.control.update(async (scope) => {
      scope.select(selectOption(first, { description: "First settings" }));
      await Promise.resolve();
      assert.true(
        scope.current,
        "a declined change preserves update authority"
      );
      scope.select(selectOption(second, { description: "Second settings" }));
    });

    assert.deepEqual(
      changes.map(([value]) => value),
      [first.id, second.id],
      "both declined writes still emit"
    );
    assert.strictEqual(
      changes[0][1],
      first,
      "the first payload is its own record"
    );
    assert.strictEqual(
      changes[1][1],
      second,
      "the second payload is its own record"
    );
    await assertNoPick(assert, engine, first);
    await assertNoPick(assert, engine, second);
    state.value = "unrelated";
    engine.resolveSingleSync("unrelated");
    state.value = second.id;
    await assertNoPick(assert, engine, second);
  });

  for (const refusal of ["veto", "parent decline"]) {
    test(`${refusal} preserves a pre-existing sighting and its settings`, async function (assert) {
      const old = { id: "known", name: "Accepted answer" };
      const rejected = { id: old.id, name: "Unaccepted pick" };
      const state = trackedObject({ value: null });
      const onChange = sinon.spy();
      if (refusal === "veto") {
        customize((spec) => spec.change(() => {}));
      }
      const engine = new SelectEngine(
        {
          options: [],
          get value() {
            return state.value;
          },
          resolveValue: () =>
            selectOption(old, { description: "Accepted answer settings" }),
        },
        { onChange }
      );
      await engine.resolveSelection(old.id);
      engine.select(
        selectOption(rejected, { description: "Rejected pick settings" })
      );

      assert.strictEqual(
        onChange.callCount,
        refusal === "veto" ? 0 : 1,
        "only a non-vetoed change reaches the declining parent"
      );
      assertHeldPick(assert, engine, old, "Accepted answer settings");
      assert.strictEqual(
        await engine.resolveSelection(old.id),
        old,
        "the refused pick does not displace an accepted sighting"
      );
      state.value = "unrelated";
      engine.resolveSingleSync("unrelated");
      state.value = old.id;
      assertHeldPick(assert, engine, old, "Accepted answer settings");
    });
  }

  for (const reset of ["await", "query clear", "filter reset", "reload"]) {
    test(`survives a late parent application after ${reset}`, async function (assert) {
      const record = { id: "late", name: "Late parent" };
      const state = trackedObject({ value: null });
      const gate = deferred();
      let application;
      const engine = new SelectEngine(
        {
          options: [],
          get value() {
            return state.value;
          },
        },
        {
          onChange: (value, payload) => {
            assert.strictEqual(
              payload,
              record,
              "the delayed parent gets the record"
            );
            application = gate.promise.then(() => (state.value = value));
          },
        }
      );
      const held = createCache(() =>
        engine.resolvedOptionFor(record.id, { kind: "held" })
      );
      assert.strictEqual(
        getValue(held),
        undefined,
        "the cached surface starts empty"
      );
      engine.setFilter("query");
      engine.select(selectOption(record, { description: "Late settings" }));
      if (reset === "query clear") {
        engine.setFilter("");
      } else if (reset === "filter reset") {
        engine.setFilter("another query");
      } else if (reset === "reload") {
        engine.reload();
      }
      await Promise.resolve();
      await assertNoPick(assert, engine, record);
      gate.resolve();
      await application;

      assertHeldPick(assert, engine, record, "Late settings");
      assert.strictEqual(
        getValue(held)?.record,
        record,
        "late application also refreshes a previously cached held surface"
      );
      assert.strictEqual(
        getValue(held)?.description,
        "Late settings",
        "the cached surface receives the accepted input settings"
      );
      assert.strictEqual(
        await engine.resolveSelection(record.id),
        record,
        "late application publishes the original pick on selection resolution"
      );
      engine.setFilter("after acceptance");
      assertHeldPick(assert, engine, record, "Late settings");
    });
  }

  test("superseded during deferred middleware leaves no trace", async function (assert) {
    const stale = { id: "stale", name: "Superseded" };
    const current = { id: "current", name: "Accepted" };
    const state = trackedObject({ value: null });
    const queued = [];
    const changes = [];
    const gate = deferred();
    customize((spec) => spec.change((next) => queued.push(next)));
    const engine = new SelectEngine(
      {
        options: [],
        get value() {
          return state.value;
        },
      },
      {
        onChange: (value, record) => {
          changes.push(record);
          state.value = value;
        },
      }
    );
    const done = engine.control.update(async (scope) => {
      scope.select(selectOption(stale, { description: "Stale settings" }));
      await gate.promise;
    });
    engine.select(selectOption(current, { description: "Current settings" }));
    assert.strictEqual(queued.length, 2, "both changes reached middleware");
    queued[1]();
    queued[0]();
    gate.resolve();
    await done;

    assert.deepEqual(changes, [current], "the superseded change never emits");
    assertHeldPick(assert, engine, current, "Current settings");
    await assertNoPick(assert, engine, stale);
    engine.setFilter("reset");
    state.value = stale.id;
    await assertNoPick(assert, engine, stale);
  });

  for (const sameKey of [false, true]) {
    test(`queued emits commit their own ${sameKey ? "same-key" : "different-key"} records and settings`, async function (assert) {
      const first = { id: "first", name: "First record" };
      const second = {
        id: sameKey ? first.id : "second",
        name: "Second record",
      };
      const state = trackedObject({ value: null });
      const queued = [];
      const changes = [];
      customize((spec) => spec.change((next) => queued.push(next)));
      const engine = new SelectEngine(
        {
          options: [],
          get value() {
            return state.value;
          },
        },
        {
          onChange: (value, record) => {
            changes.push(record);
            state.value = value;
          },
        }
      );
      await engine.control.update((scope) => {
        scope.select(selectOption(first, { description: "First settings" }));
        scope.select(selectOption(second, { description: "Second settings" }));
      });
      assert.strictEqual(
        queued.length,
        2,
        "each emit has its own continuation"
      );
      queued[0]();
      assert.strictEqual(
        changes[0],
        first,
        "the first payload keeps its record"
      );
      assertHeldPick(assert, engine, first, "First settings");
      assert.strictEqual(
        await engine.resolveSelection(first.id),
        first,
        "the first application publishes only its own sighting"
      );
      if (!sameKey) {
        await assertNoPick(assert, engine, second);
      }
      queued[1]();
      assert.strictEqual(
        changes[1],
        second,
        "the second payload keeps its record"
      );
      assertHeldPick(assert, engine, second, "Second settings");
      assert.strictEqual(
        await engine.resolveSelection(second.id),
        second,
        "the second application publishes its own sighting"
      );
    });
  }

  for (const authority of ["valueRecords", "local source", "at-rest extras"]) {
    test(`preserves the ${authority} record chosen for its emit`, async function (assert) {
      const provided = { id: "key", name: "Caller record" };
      const local = { id: provided.id, name: "Local record" };
      const extra = { id: provided.id, name: "At-rest record" };
      const copy = { id: provided.id, name: "Picked copy" };
      const expected = {
        valueRecords: provided,
        "local source": local,
        "at-rest extras": extra,
      }[authority];
      const state = trackedObject({
        value: null,
        provided: authority === "valueRecords" ? [provided] : [],
        local: authority === "at-rest extras" ? [] : [local],
        extras: [extra],
      });
      const changes = [];
      const middleware = sinon.spy((next) => next());
      customize((spec) => spec.change(middleware));
      const engine = new SelectEngine(
        {
          get value() {
            return state.value;
          },
          get valueRecords() {
            return state.provided;
          },
          options: () => state.local,
          extraOptions: (snapshot) =>
            snapshot.filter === "" ? state.extras : [],
        },
        { onChange: (value, record) => changes.push([value, record]) }
      );
      engine.setFilter("query");
      engine.select(selectOption(copy, { description: "Picked settings" }));
      assert.strictEqual(changes[0][1], expected, "the payload uses rules 1–3");
      assert.strictEqual(
        middleware.firstCall.args[1].records,
        expected,
        "middleware shares the authoritative staged record"
      );
      state.provided = [];
      state.local = [];
      state.extras = [];
      engine.setFilter("");
      state.value = changes[0][0];

      assertHeldPick(assert, engine, expected, "Picked settings");
      assert.strictEqual(
        await engine.resolveSelection(expected.id),
        expected,
        "acceptance remembers the emit's authoritative record after its source disappears"
      );
    });
  }

  test("replaces an older sighting with its own record", async function (assert) {
    const old = { id: "key", name: "Older answer" };
    const fresh = { id: old.id, name: "New pick" };
    const state = trackedObject({ value: null });
    const engine = new SelectEngine(
      {
        options: [],
        get value() {
          return state.value;
        },
        resolveValue: () => old,
      },
      {
        onChange: (value, record) => {
          assert.strictEqual(record, fresh, "the payload uses the newer pick");
          state.value = value;
        },
      }
    );
    assert.strictEqual(
      await engine.resolveSelection(old.id),
      old,
      "an older sighting exists"
    );
    engine.select(selectOption(fresh, { description: "Fresh settings" }));

    assertHeldPick(assert, engine, fresh, "Fresh settings");
    assert.strictEqual(
      await engine.resolveSelection(fresh.id),
      fresh,
      "the newer sighting wins resolution"
    );
  });

  test("real record replaces a cached unresolved fallback", async function (assert) {
    const record = { id: "key", name: "Real record" };
    const state = trackedObject({ value: null });
    const engine = new SelectEngine(
      {
        options: [],
        get value() {
          return state.value;
        },
      },
      { onChange: (value) => (state.value = value) }
    );
    const fallback = await engine.resolveSelection(record.id);
    assert.true(
      engine.isUnresolvedRecord(fallback),
      "the key starts with a cached fallback"
    );
    engine.select(selectOption(record, { description: "Real settings" }));

    assertHeldPick(assert, engine, record, "Real settings");
    assert.strictEqual(
      await engine.resolveSelection(record.id),
      record,
      "the real pick outranks the fallback"
    );
    assert.false(
      engine.resolvedOptionFor(record.id, { kind: "held" }).unresolved,
      "the held resolved option is resolved"
    );
  });

  test("record and settings drop on a held-to-unheld transition", async function (assert) {
    const record = { id: "key", name: "Accepted pick" };
    const state = trackedObject({ value: null });
    const engine = new SelectEngine(
      {
        options: [],
        get value() {
          return state.value;
        },
      },
      { onChange: (value) => (state.value = value) }
    );
    engine.select(selectOption(record, { description: "Old pick settings" }));
    assertHeldPick(assert, engine, record, "Old pick settings");
    state.value = null;
    await assertNoPick(assert, engine, record);
    state.value = record.id;
    await assertNoPick(assert, engine, record);
    engine.setFilter("reset");
    engine.reload();
    await assertNoPick(assert, engine, record);
  });

  for (const origin of ["page", "resolver"]) {
    test(`lifecycle keeps a merely absent ${origin} sighting until it becomes held and is dropped`, async function (assert) {
      const record = { id: "known", name: "Known before held" };
      const state = trackedObject({ value: null });
      const engine = new SelectEngine(
        mergeArgs(
          origin === "page"
            ? { load: () => [record], resolveValue: () => undefined }
            : { options: [], resolveValue: () => record },
          {
            get value() {
              return state.value;
            },
          }
        )
      );
      if (origin === "page") {
        await engine.loadOptions(engine.loadContext);
      } else {
        await engine.resolveSelection(record.id);
      }
      for (const value of [null, "unrelated", null, record.id]) {
        state.value = value;
        assertHeldPick(assert, engine, record, undefined);
        assert.strictEqual(
          await engine.resolveSelection(record.id),
          record,
          "absence alone never drops an independently accepted sighting"
        );
      }
      state.value = null;
      assert.strictEqual(
        engine.resolveSingleSync(record.id),
        undefined,
        "leaving the held set drops the sighting without a filter reset"
      );
      assert.strictEqual(
        engine.resolvedOptionFor(record.id, { kind: "held" }),
        undefined,
        "the held surface also forgets the dropped sighting"
      );
    });
  }

  test("legacy select(value) emits the ledger record instead of an id stub", async function (assert) {
    const { run } = await import("@ember/runloop");
    const { clearCallbacks } =
      await import("discourse/select-kit/lib/plugin-api");
    const { default: DeprecationCounter } =
      await import("discourse/tests/helpers/deprecation-counter");
    const { disableRaiseOnDeprecation, enableRaiseOnDeprecation } =
      await import("discourse/tests/helpers/raise-on-deprecation");
    const record = {
      id: "known",
      name: "Rich ledger record",
      detail: "Retained",
    };
    const state = trackedObject({ value: null });
    const changes = [];
    let selectKit;
    disableRaiseOnDeprecation();
    const warn = sinon.stub(console, "warn");
    const counter = sinon.stub(DeprecationCounter.prototype, "incrementCount");
    try {
      withPluginApi((api) => {
        api.modifySelectKit("staged-pick-bridge").appendContent((component) => {
          selectKit = component.selectKit;
          return [];
        });
      });
      const engine = new SelectEngine(
        {
          kind: "staged-pick-bridge",
          options: [],
          get value() {
            return state.value;
          },
          resolveValue: () => record,
        },
        {
          onChange: (value, payload) => {
            changes.push(payload);
            state.value = value;
          },
        }
      );
      await engine.resolveSelection(record.id);
      run(() => engine.buildRows([]));
      selectKit.select(record.id);

      assert.strictEqual(changes.length, 1, "the legacy call emits once");
      assert.strictEqual(
        changes[0],
        record,
        "the legacy payload is the ledger's rich record"
      );
      assertHeldPick(assert, engine, record, undefined);
    } finally {
      clearCallbacks();
      counter.restore();
      warn.restore();
      enableRaiseOnDeprecation();
    }
  });

  test("re-confirm receives the key-scope record instead of the passed copy", function (assert) {
    const record = { id: "held", name: "Authoritative" };
    const copy = { id: record.id, name: "Passed copy" };
    const state = trackedObject({ value: record.id });
    const onReconfirm = sinon.spy();
    const onChange = sinon.spy();
    const origin = { programmatic: true };
    const engine = new SelectEngine(
      {
        options: [record],
        get value() {
          return state.value;
        },
      },
      { onReconfirm, onChange }
    );
    engine.select(
      selectOption(copy, { description: "Unaccepted re-confirm settings" }),
      origin
    );

    assert.true(onReconfirm.calledOnce, "the held key is re-confirmed once");
    assert.strictEqual(
      onReconfirm.firstCall.args[0],
      record,
      "re-confirm receives the ledger record"
    );
    assert.strictEqual(
      onReconfirm.firstCall.args[1],
      origin,
      "the origin is preserved"
    );
    assert.false(onChange.called, "re-confirm emits no change");
    assertHeldPick(assert, engine, record, undefined);
  });

  test("allowCreate maps displayed membership to key-scope records", function (assert) {
    const provided = { id: "provided", name: "Caller record" };
    const local = { id: "local", name: "Local record" };
    const outside = { id: "outside", name: "Outside displayed membership" };
    const own = { id: "own", name: "View-only record" };
    const localCopy = { id: local.id, name: "Local copy" };
    const providedCopy = { id: provided.id, name: "Caller copy" };
    const allowCreate = sinon.spy(() => false);
    const engine = new SelectEngine({
      options: [outside, local],
      valueRecords: [provided],
      allowCreate,
      createOption: (filter) => ({ id: filter, name: filter }),
    });
    engine.setFilter("new value");
    engine.buildRows([localCopy, providedCopy, own]);

    assert.true(
      allowCreate.calledOnce,
      "the displayed snapshot is checked once"
    );
    const [filter, records] = allowCreate.firstCall.args;
    assert.strictEqual(filter, "new value", "the current filter is preserved");
    assert.strictEqual(
      records.length,
      3,
      "only displayed membership reaches the predicate"
    );
    for (const [index, record] of [local, provided, own].entries()) {
      assert.strictEqual(
        records[index],
        record,
        "membership order stays intact while each record is resolved by key"
      );
    }
  });

  test("batch keeps each eligible input's settings and the B C payload pin", async function (assert) {
    const held = { id: "1", name: "Held without a record" };
    const B = { id: 2, name: "B" };
    const C = { id: 3, name: "C" };
    const state = trackedObject({ value: [held.id] });
    const changes = [];
    const action = sinon.spy();
    const middleware = sinon.spy((next) => next());
    customize((spec) => spec.change(middleware));
    const engine = new SelectEngine(
      {
        multiple: true,
        maximum: 3,
        options: [],
        get value() {
          return state.value;
        },
      },
      {
        onChange: (value, records) => {
          changes.push([value, records]);
          state.value = value;
        },
      }
    );
    engine.selectMany([
      held,
      selectOption(B, { disabled: true, description: "Skipped disabled" }),
      selectOption(B, { onSelect: action }),
      selectOption(B, { description: "B settings" }),
      selectOption({ ...B, id: "2" }, { description: "Skipped duplicate" }),
      selectOption(C, { description: "C settings" }),
      selectOption({ id: 4, name: "Capped" }, { description: "Skipped cap" }),
    ]);

    assert.deepEqual(
      changes.map(([value]) => value),
      [["1", 2, 3]],
      "the existing held id and eligible native ids are preserved"
    );
    assert.strictEqual(
      changes[0][1].length,
      2,
      "the unresolved held id adds no fabricated payload record"
    );
    assert.strictEqual(
      changes[0][1][0],
      B,
      "the first payload record is B itself"
    );
    assert.strictEqual(
      changes[0][1][1],
      C,
      "the second payload record is C itself"
    );
    assert.true(middleware.calledOnce, "the batch runs middleware once");
    assert.false(action.called, "batch actions do not run");
    for (const record of [B, C]) {
      assertHeldPick(assert, engine, record, `${record.name} settings`);
    }
    const resolved = await engine.resolveSelection([B.id, C.id]);
    assert.strictEqual(resolved[0], B, "batch resolution keeps B's identity");
    assert.strictEqual(resolved[1], C, "batch resolution keeps C's identity");
    assert.strictEqual(
      engine.resolveSingleSync(4),
      undefined,
      "a capped input leaves no sighting"
    );
  });

  test("single-mode selectMany forwards the eligible input with its settings", function (assert) {
    const held = { id: "held", name: "Held" };
    const skipped = { id: "disabled", name: "Disabled" };
    const record = { id: "chosen", name: "Chosen" };
    const state = trackedObject({ value: held.id });
    const changes = [];
    const engine = new SelectEngine(
      {
        options: [],
        get value() {
          return state.value;
        },
      },
      {
        onChange: (value, payload) => {
          changes.push(payload);
          state.value = value;
        },
      }
    );
    engine.selectMany([
      held,
      selectOption(skipped, { disabled: true }),
      selectOption(record, { description: "Chosen settings" }),
      { id: "later", name: "Later" },
    ]);

    assert.strictEqual(
      changes.length,
      1,
      "single mode chooses only one eligible input"
    );
    assert.strictEqual(
      changes[0],
      record,
      "onChange receives the input's record"
    );
    assertHeldPick(assert, engine, record, "Chosen settings");
    assert.strictEqual(
      engine.resolveSingleSync(skipped.id),
      undefined,
      "a skipped disabled input leaves no sighting"
    );
    assert.strictEqual(
      engine.resolveSingleSync("later"),
      undefined,
      "later inputs are untouched"
    );
  });

  test("enabled callbacks receive original records for bare and wrapped inputs", function (assert) {
    const bare = { id: "bare", name: "Bare" };
    const wrapped = { id: "wrapped", name: "Wrapped" };
    const state = trackedObject({ value: null });
    const onChange = sinon.spy((value) => (state.value = value));
    const middleware = sinon.spy((next) => next());
    customize((spec) => spec.change(middleware));
    const engine = new SelectEngine(
      {
        options: [],
        get value() {
          return state.value;
        },
      },
      { onChange }
    );
    engine.control.select(bare);
    engine.control.select(
      selectOption(wrapped, { description: "Wrapped settings" })
    );

    for (const [index, record] of [bare, wrapped].entries()) {
      assert.strictEqual(
        onChange.getCall(index).args[1],
        record,
        "onChange receives the original record, never the option"
      );
      assert.strictEqual(
        middleware.getCall(index).args[1].records,
        record,
        "middleware receives the same original record"
      );
    }
    assertHeldPick(assert, engine, wrapped, "Wrapped settings");
  });

  module("held value changes", function () {
    const emptyReads = {
      resolveSelection: (engine, empty) => engine.resolveSelection(empty),
      resolveSingleSync: (engine) => engine.resolveSingleSync(null),
      hasUnresolvedSelection: (engine) => engine.hasUnresolvedSelection,
    };

    for (const [read, readEmpty] of Object.entries(emptyReads)) {
      for (const multiple of [false, true]) {
        test(`an emptied ${multiple ? "multi" : "single"} value forgets its pick when only ${read} observes it`, async function (assert) {
          const picked = { id: "a", name: "Picked" };
          const fresh = { id: "a", name: "Fresh answer" };
          const empty = multiple ? [] : null;
          const state = trackedObject({ value: empty });
          const resolveValue = sinon.spy(() => fresh);
          const engine = new SelectEngine(
            {
              multiple,
              options: [],
              get value() {
                return state.value;
              },
              resolveValue,
            },
            { onChange: (value) => (state.value = value) }
          );
          engine.select(selectOption(picked, { description: "Old settings" }));
          assert.strictEqual(
            engine.resolvedOptionFor("a", { kind: "held" })?.record,
            picked,
            "the pick is accepted"
          );

          state.value = empty;
          readEmpty(engine, empty);
          state.value = multiple ? ["a"] : "a";

          const resolved = await engine.resolveSelection(state.value);
          assert.strictEqual(
            multiple ? resolved[0] : resolved,
            fresh,
            "the reapplied value resolves afresh"
          );
          assert.true(resolveValue.calledOnce, "the resolver is asked again");
          assert.strictEqual(
            engine.resolvedOptionFor("a", { kind: "held" })?.description,
            undefined,
            "the old pick's settings are gone"
          );
        });
      }
    }

    test("a later emit supersedes a pick still waiting for the parent", function (assert) {
      const first = { id: "first", name: "First" };
      const second = { id: "second", name: "Second" };
      const state = trackedObject({ value: null });
      const engine = new SelectEngine(
        {
          options: [],
          get value() {
            return state.value;
          },
        },
        { onChange: () => {} }
      );
      engine.select(selectOption(first, { description: "First settings" }));
      engine.select(selectOption(second, { description: "Second settings" }));
      state.value = first.id;

      assert.notStrictEqual(
        engine.resolveSingleSync(first.id),
        first,
        "the superseded pick is not published when its value arrives late"
      );
      assert.strictEqual(
        engine.resolvedOptionFor(first.id, { kind: "held" })?.description,
        undefined,
        "the superseded pick's settings never show"
      );
    });

    test("dropping many held keys at once reads each sighting's key a bounded number of times", async function (assert) {
      const count = 300;
      let reads = 0;
      const rows = Array.from({ length: count }, (_, index) => ({
        get id() {
          reads++;
          return index + 1;
        },
        name: `Row ${index + 1}`,
      }));
      const state = trackedObject({
        value: rows.map((_, index) => index + 1),
      });
      const engine = new SelectEngine({
        multiple: true,
        load: () => rows,
        resolveValue: () => undefined,
        get value() {
          return state.value;
        },
      });
      await engine.loadOptions(engine.loadContext);
      engine.resolveSingleSync(count);

      state.value = [count];
      reads = 0;
      assert.strictEqual(
        engine.resolveSingleSync(count),
        rows[count - 1],
        "the remaining held key keeps its record"
      );
      assert.true(
        reads <= count * 4,
        `dropping ${count - 1} keys read keys ${reads} times; one sweep per dropped key would read them about ${(count * count) / 2} times`
      );
    });
  });
});

module("Unit | ui-kit | SelectEngine | list view", function (hooks) {
  setupTest(hooks);

  let withPluginApi;
  hooks.before(async function () {
    ({ withPluginApi } = await import("discourse/lib/plugin-api"));
  });

  function customize(setup) {
    withPluginApi((api) =>
      api.registerValueTransformer("select-customizations", ({ value }) =>
        value.forAll(setup)
      )
    );
  }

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

  test("legacy copies contribute empty presentation without replacing the record", async function (assert) {
    const { getOwner } = await import("@ember/owner");
    const { clearCallbacks } =
      await import("discourse/select-kit/lib/plugin-api");
    const { default: DeprecationCounter } =
      await import("discourse/tests/helpers/deprecation-counter");
    const { disableRaiseOnDeprecation, enableRaiseOnDeprecation } =
      await import("discourse/tests/helpers/raise-on-deprecation");
    const record = Object.freeze({
      id: "a",
      title: "Original",
      detail: "Original detail",
    });
    disableRaiseOnDeprecation();
    const warning = sinon.stub(console, "warn");
    const counter = sinon.stub(DeprecationCounter.prototype, "incrementCount");
    try {
      withPluginApi((api) =>
        api.modifySelectKit("list-view").replaceContent((_facade, records) =>
          records.map((entry) => ({
            ...entry,
            title: "",
            detail: "",
            description: "",
          }))
        )
      );
      const engine = new SelectEngine(
        {
          kind: "list-view",
          options: [record],
          labelField: "title",
          descriptionField: "detail",
        },
        {
          legacy: {
            owner: getOwner(this),
            getElement: () => document.createElement("div"),
            isDestroyed: () => false,
          },
        }
      );
      const [row] = engine.buildRows([
        selectOption(record, { description: "Earlier explicit detail" }),
      ]);
      assert.strictEqual(
        row.record,
        record,
        "a legacy copy never becomes the record"
      );
      assert.strictEqual(
        row.resolved?.label,
        "",
        "the copy can suppress the label"
      );
      assert.strictEqual(
        row.resolved?.description,
        undefined,
        "the copy can suppress an earlier explicit description"
      );
      assert.strictEqual(
        row.resolved?.properties.description,
        "",
        "the empty override is retained explicitly"
      );
    } finally {
      clearCallbacks();
      enableRaiseOnDeprecation();
      warning.restore();
      counter.restore();
    }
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

  for (const property of ["label", "description", "icon"]) {
    test(`legacy copies override inherited source ${property}`, async function (assert) {
      const { getOwner } = await import("@ember/owner");
      const { withPluginApi: legacyPluginApi } =
        await import("discourse/lib/plugin-api");
      const { clearCallbacks } =
        await import("discourse/select-kit/lib/plugin-api");
      const { default: DeprecationCounter } =
        await import("discourse/tests/helpers/deprecation-counter");
      const { disableRaiseOnDeprecation, enableRaiseOnDeprecation } =
        await import("discourse/tests/helpers/raise-on-deprecation");
      const record = Object.freeze({
        id: "a",
        name: "Apple",
        detail: "Original detail",
        glyph: "apple-whole",
      });
      const source = selectOption(record, {
        disabled: true,
        label: "Source alias",
        description: "Source detail",
        icon: "star",
      });
      const expected = {
        label: "Legacy alias",
        description: "Legacy detail",
        icon: "heart",
      };
      disableRaiseOnDeprecation();
      const warning = sinon.stub(console, "warn");
      const counter = sinon.stub(
        DeprecationCounter.prototype,
        "incrementCount"
      );
      try {
        legacyPluginApi((api) =>
          api.modifySelectKit("list-view").replaceContent((_facade, records) =>
            records.map((entry) => ({
              ...entry,
              name: expected.label,
              detail: expected.description,
              glyph: expected.icon,
            }))
          )
        );
        const engine = new SelectEngine(
          {
            kind: "list-view",
            options: [source],
            descriptionField: "detail",
            iconField: "glyph",
          },
          {
            legacy: {
              owner: getOwner(this),
              getElement: () => document.createElement("div"),
              isDestroyed: () => false,
            },
          }
        );
        const [row] = engine.buildRows([source]);

        assert.strictEqual(
          row.resolved?.[property],
          expected[property],
          `the legacy copy's ${property} overrides the inherited source setting`
        );
        assert.strictEqual(
          row.record,
          record,
          "the legacy presentation keeps the canonical record"
        );
        assert.true(
          row.resolved?.disabled,
          "the legacy copy retains unrelated source behavior"
        );
      } finally {
        clearCallbacks();
        enableRaiseOnDeprecation();
        warning.restore();
        counter.restore();
      }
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

module("Unit | ui-kit | SelectEngine | local inputs", function (hooks) {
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
      engine.resolvedOptionFor("a", { kind: "held", input: before.options[0] })
        .record,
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
    const held = engine.resolvedOptionFor("a", { kind: "held", input: alpha });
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
});

module("Unit | ui-kit | SelectEngine | held view", function (hooks) {
  setupTest(hooks);
  setupLegacyBridgeCallbacks(hooks);

  let withPluginApi;
  hooks.before(async function () {
    ({ withPluginApi } = await import("discourse/lib/plugin-api"));
  });

  function customize(setup) {
    withPluginApi((api) =>
      api.registerValueTransformer("select-customizations", ({ value }) =>
        value.forAll(setup)
      )
    );
  }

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
    const item = () => engine.heldOption?.(record);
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
    const item = engine.heldOption?.(stale);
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
      floorEngine.heldOption?.(floor)?.record,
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
    const view = createCache(() => engine.heldOption?.(held));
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
      local.heldOption?.(held)?.label,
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
    const before = engine.heldOption?.(record);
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
      const held = engine.heldOption?.(record);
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

  test("a row picked under a query leaves its query-only settings in the list", async function (assert) {
    const record = { id: "a", name: "Record" };
    const input = selectOption(record, { description: "Source detail" });
    customize((spec) =>
      spec.content((options, { filter }) =>
        options.map((option) =>
          filter ? option.with({ label: `Results for ${filter}` }) : option
        )
      )
    );
    const state = trackedObject({ value: null });
    // Only a search finds the record, so at rest the chip has nothing but the pick to go on.
    const engine = new SelectEngine(
      {
        load: async (filter) => (filter ? [input] : []),
        get value() {
          return state.value;
        },
      },
      { onChange: (value) => (state.value = value) }
    );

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
      engine.heldOption?.(records[1])?.label,
      "Held B",
      "dropping a held input preserves its original presentation"
    );
    assert.strictEqual(
      engine.heldOption?.(records[1])?.icon,
      "star",
      "the dropped input keeps its properties"
    );
    assert.strictEqual(
      engine.heldOption?.(records[1])?.record,
      records[1],
      "the dropped held record remains intact"
    );
    assert.strictEqual(
      engine.heldOption?.(records[0])?.label,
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
    const view = createCache(() => engine.heldOption?.(record));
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
    const empty = engine.heldOption?.(record);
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
    const derived = engine.heldOption?.(record);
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
      engine.heldOption?.(record)?.label,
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
      engine.heldOption?.(record)?.label,
      "Content After",
      "held content re-derives presentation"
    );
    assert.strictEqual(
      engine.heldOption?.(record)?.description,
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
    const item = engine.heldOption?.(fallback);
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
    const named = engine.heldOption?.(fallback);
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
      engine.heldOption?.(recovered)?.label,
      "Recovered",
      "the held view follows the retried result"
    );
    assert.false(
      engine.heldOption?.(recovered)?.unresolved,
      "the retried resolved option is resolved"
    );
  });

  test("excludes legacy content while the list still applies it", async function (assert) {
    const { getOwner } = await import("@ember/owner");
    const record = { id: "a", name: "Record" };
    const legacy = sinon.spy((_facade, records) =>
      records.map((entry) => ({ ...entry, name: "Legacy list" }))
    );
    withPluginApi((api) =>
      api.modifySelectKit("held-view").replaceContent(legacy)
    );
    customize((spec) =>
      spec.content((options) =>
        options.map((option) => option.with({ icon: "star" }))
      )
    );
    const engine = new SelectEngine(
      {
        kind: "held-view",
        options: [record],
        get value() {
          return record.id;
        },
      },
      {
        legacy: {
          owner: getOwner(this),
          getElement: () => document.createElement("div"),
          isDestroyed: () => false,
        },
      }
    );
    const held = engine.heldOption?.(record);
    assert.strictEqual(
      held?.icon,
      "star",
      "native content runs on the held view"
    );
    assert.strictEqual(
      held?.label,
      "Record",
      "legacy presentation never enters the held view"
    );
    assert.true(
      legacy.notCalled,
      "reading held content never invokes the legacy bridge"
    );
    const [row] = engine.buildRows([record]);
    assert.strictEqual(
      row.resolved.label,
      "Legacy list",
      "the bridge is still active in the list"
    );
    assert.strictEqual(
      row.record,
      held?.record,
      "the legacy copy never replaces the shared record"
    );
    assert.strictEqual(
      engine.heldOption?.(record)?.label,
      "Record",
      "a list build cannot contaminate held presentation"
    );
    assert.strictEqual(
      legacy.callCount,
      1,
      "only the list invokes legacy content"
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

module("Unit | ui-kit | SelectEngine | disabled picks", function (hooks) {
  setupTest(hooks);
  setupLegacyBridgeCallbacks(hooks);

  let withPluginApi;
  hooks.before(async function () {
    ({ withPluginApi } = await import("discourse/lib/plugin-api"));
  });

  function appendLegacyContent(callback) {
    withPluginApi((api) =>
      api.modifySelectKit("disabled-picks-bridge").appendContent(callback)
    );
  }

  const paths = {
    "engine.select": (engine, input) => engine.select(input),
    "engine.toggle": (engine, input) => engine.toggle(input),
    "engine.activate": (engine, input) => engine.activate(input),
    "engine.selectMany": (engine, input) => engine.selectMany([input]),
    "control.select": (engine, input) => engine.control.select(input),
    "control.selectMany": (engine, input) => engine.control.selectMany([input]),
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

    test(`legacy selectKit.select respects ${source} for both value-only and supplied-record calls`, function (assert) {
      const record = { id: "blocked", name: "Blocked" };
      const disabled = selectOption(record, { disabled: true });
      let selectKit;
      appendLegacyContent((component) => {
        selectKit = component.selectKit;
        return [];
      });
      const onChange = sinon.spy();
      const engine = new SelectEngine(
        {
          kind: "disabled-picks-bridge",
          options: source === "list" ? [disabled] : [],
          valueRecords: source === "valueRecords" ? [disabled] : [],
        },
        { onChange }
      );
      engine.buildRows(engine.loadOptions());

      selectKit.select(record.id);
      assert.strictEqual(
        onChange.callCount,
        0,
        "a value-only legacy pick cannot bypass disabled"
      );
      selectKit.select(record.id, { ...record, name: "Legacy copy" });
      assert.strictEqual(
        onChange.callCount,
        0,
        "a supplied legacy record cannot bypass disabled"
      );
      assert.strictEqual(
        engine.value,
        null,
        "the legacy pick leaves the value unchanged"
      );
    });
  }

  test("legacy selectKit.select of an unknown value emits that value under any valueField", function (assert) {
    let selectKit;
    appendLegacyContent((component) => {
      selectKit = component.selectKit;
      return [];
    });
    const onChange = sinon.spy();
    const engine = new SelectEngine(
      { kind: "disabled-picks-bridge", options: [], valueField: "slug" },
      { onChange }
    );
    engine.buildRows(engine.loadOptions());

    selectKit.select("fresh");

    assert.strictEqual(
      onChange.firstCall?.args[0],
      "fresh",
      "the value the legacy code asked for"
    );
  });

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

  function registerLegacyContent(content, callback) {
    withPluginApi((api) =>
      api.modifySelectKit("disabled-picks-bridge")[content](callback)
    );
  }

  for (const content of ["replaceContent", "appendContent"]) {
    test(`selectKit.select and control.select refuse a row shown disabled by legacy ${content}`, function (assert) {
      const blocked = { id: "blocked", name: "Blocked" };
      const enabled = { id: "enabled", name: "Enabled" };
      let selectKit;
      // Registered once: each path's engine re-points selectKit when it builds its rows.
      registerLegacyContent(content, (component, records) => {
        selectKit = component.selectKit;
        return content === "replaceContent"
          ? records.map((record) =>
              record.id === blocked.id ? { ...record, disabled: true } : record
            )
          : [{ ...blocked, disabled: true }];
      });

      for (const path of ["selectKit.select", "control.select"]) {
        const state = trackedObject({ value: null });
        const onChange = sinon.spy((value) => (state.value = value));
        const engine = new SelectEngine(
          {
            kind: "disabled-picks-bridge",
            options:
              content === "replaceContent" ? [blocked, enabled] : [enabled],
            get value() {
              return state.value;
            },
          },
          { onChange }
        );
        const rows = engine.buildRows(engine.loadOptions());
        assert.true(
          rows.find((row) => row.value === blocked.id)?.flags.disabled,
          `${path}: the built list shows the legacy row disabled`
        );

        if (path === "selectKit.select") {
          selectKit.select(blocked.id);
        } else {
          engine.control.select(blocked);
        }

        assert.strictEqual(
          onChange.callCount,
          0,
          `${path}: a pick of the displayed legacy disabled key emits nothing`
        );
        assert.strictEqual(
          state.value,
          null,
          `${path}: the caller's value stays empty`
        );

        if (path === "selectKit.select") {
          selectKit.select(enabled.id);
        } else {
          engine.control.select(enabled);
        }
        assert.strictEqual(
          onChange.callCount,
          1,
          `${path}: the same API still permits the enabled row`
        );
        assert.strictEqual(
          state.value,
          enabled.id,
          `${path}: the caller accepts only the enabled key`
        );
      }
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
    const firstRows = engine.buildRows([selectOption(a, { disabled: false })]);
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
});
