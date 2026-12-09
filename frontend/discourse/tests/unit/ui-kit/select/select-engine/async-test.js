import { destroy } from "@ember/destroyable";
import { isSettled, settled } from "@ember/test-helpers";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import { INPUT_DELAY } from "discourse/lib/environment";
import {
  controlledEngine,
  customizeSelects,
  holdChanges,
} from "discourse/tests/helpers/ui-kit/select/select-customization-helpers";
import LoadFeedbackTracker from "discourse/ui-kit/select/-internals/coordinators/load-feedback";
import {
  PagedSource,
  SelectState,
} from "discourse/ui-kit/select/-internals/engine/select-sources";
import SelectEngine, {
  selectOption,
} from "discourse/ui-kit/select/select-engine";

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
module(
  "Unit | ui-kit | select | SelectEngine | deferred load start",
  function (hooks) {
    setupTest(hooks);

    function pagedSource(load) {
      const state = new SelectState();
      const source = new PagedSource({
        resolveLoad: () => load,
        state,
        keyOf: (option) => String(option.record.id),
        wrap: (entries) => entries.map((entry) => selectOption(entry)),
      });
      return { source, state };
    }

    test("a new request calls the loader after the current task, not during it", async function (assert) {
      let calls = 0;
      const { source } = pagedSource(() => {
        calls++;
        return [{ id: 1, name: "One" }];
      });

      const rows = source.rows({ signal: new AbortController().signal });
      assert.strictEqual(calls, 0, "the loader is not called synchronously");

      await Promise.resolve();
      assert.strictEqual(calls, 1, "the loader runs once the task yields");
      assert.deepEqual(
        recordsOf(await rows).map((item) => item.id),
        [1],
        "the deferred request still answers"
      );
    });

    test("a request aborted before it starts never calls the loader", async function (assert) {
      let calls = 0;
      const { source } = pagedSource(() => {
        calls++;
        return [{ id: 1, name: "One" }];
      });

      const controller = new AbortController();
      const rows = source.rows({ signal: controller.signal });
      controller.abort();
      await rows;

      assert.strictEqual(calls, 0, "an abandoned request is never sent");
      assert.false(
        source.awaitingFirstPage(),
        "the request still reads as over, so nothing stays busy"
      );
      assert.false(source.pending(), "nothing reads as in flight");

      await source.rows({ signal: new AbortController().signal });
      assert.strictEqual(
        calls,
        1,
        "an unsent request never authorizes reusing the empty accumulator"
      );
    });

    test("a request reset before it starts never calls the loader", async function (assert) {
      let calls = 0;
      const { source } = pagedSource(() => {
        calls++;
        return [{ id: 1, name: "One" }];
      });

      const rows = source.rows({ signal: new AbortController().signal });
      source.reset();
      await rows;

      assert.strictEqual(calls, 0, "a superseded request is never sent");
      assert.true(
        source.awaitingFirstPage(),
        "a superseded request stamps no completion"
      );

      await source.rows({ signal: new AbortController().signal });
      assert.strictEqual(calls, 1, "a superseded request stamps no success");
    });

    test("a loader that throws synchronously settles as a failed load", async function (assert) {
      let calls = 0;
      const engine = new SelectEngine({
        load: () => {
          calls++;
          throw new Error("boom");
        },
      });

      let result;
      let threw = false;
      try {
        result = engine.loadOptions(engine.loadContext);
      } catch {
        threw = true;
      }

      assert.false(threw, "the throw becomes a rejection");
      await assert.rejects(result, /boom/, "the rejection carries the error");
      assert.false(engine.serverPending, "the failed load reads as finished");

      await engine.loadOptions(engine.loadContext).catch(() => {});
      assert.strictEqual(
        calls,
        2,
        "the next load asks again instead of reusing the empty accumulator"
      );
    });

    test("serverQueryPending is true only while a new query is in flight", async function (assert) {
      const engine = new SelectEngine({
        load: (filter, { offset = 0 }) => ({
          options: [{ id: `${filter}-${offset}`, name: "Row" }],
          hasMore: true,
        }),
      });

      await engine.loadOptions(engine.loadContext);
      assert.false(
        engine.serverQueryPending,
        "a settled list has no query in flight"
      );

      engine.setFilter("q");
      assert.true(
        engine.serverQueryPending,
        "a new filter is a query in flight"
      );

      await engine.loadOptions(engine.loadContext);
      assert.false(engine.serverQueryPending, "the query settled");

      engine.revealMore();
      assert.true(engine.serverPending, "the reveal is in flight");
      assert.false(engine.serverQueryPending, "a reveal is not a new query");

      await engine.loadOptions(engine.loadContext);
      engine.reload();
      assert.true(engine.serverPending, "the reload is in flight");
      assert.false(engine.serverQueryPending, "a reload is not a new query");
    });

    test("load feedback waits out the filter debounce only for a new query", function (assert) {
      const engine = { serverQueryPending: false };
      const feedback = new LoadFeedbackTracker({
        engine,
        getFilterDebounceDelay: () => INPUT_DELAY,
        getSkeletonCountArg: () => undefined,
      });

      assert.strictEqual(
        feedback._loadFeedbackDelay,
        250,
        "a reveal or reload starts at once, so it is not charged the debounce"
      );

      engine.serverQueryPending = true;
      assert.strictEqual(
        feedback._loadFeedbackDelay,
        250 + INPUT_DELAY,
        "a new query is charged the debounce it waited for"
      );
    });

    test("an immediate reload flags its own query until the next query starts", async function (assert) {
      const engine = new SelectEngine({
        load: (filter) => [{ id: filter || "row", name: "Row" }],
      });
      await engine.loadOptions(engine.loadContext);

      assert.false(
        engine.immediateLoadFeedback,
        "a settled list is not flagged"
      );

      engine.control.reload({ immediate: true });
      assert.true(
        engine.immediateLoadFeedback,
        "an immediate reload flags its query"
      );

      engine.control.reload();
      assert.false(
        engine.immediateLoadFeedback,
        "a plain reload starts a query of its own, unflagged"
      );

      engine.control.reload({ immediate: true });
      engine.setFilter("q");
      assert.false(
        engine.immediateLoadFeedback,
        "typing starts a new query, which waits as usual"
      );
    });

    test("an immediate reload shows the skeleton without waiting for the delay", function (assert) {
      const engine = {
        immediateLoadFeedback: false,
        serverAwaitingFirstPage: false,
        serverPending: true,
        serverQueryPending: false,
        serverRevealPending: false,
      };
      const feedback = new LoadFeedbackTracker({
        engine,
        getFilterDebounceDelay: () => INPUT_DELAY,
        getSkeletonCountArg: () => undefined,
      });

      assert.false(
        feedback.showingSkeleton,
        "a plain reload keeps the rows until the delay passes"
      );

      engine.immediateLoadFeedback = true;
      assert.true(
        feedback.showingSkeleton,
        "an immediate reload shows it at once"
      );
      assert.false(feedback.retainRowsWhileReloading);

      engine.serverPending = false;
      assert.false(
        feedback.showingSkeleton,
        "the skeleton leaves when the load settles"
      );
    });
  }
);
module(
  "Unit | ui-kit | select | SelectEngine | async update",
  function (hooks) {
    setupTest(hooks);

    const A = { id: 1, name: "A" };
    const B = { id: 2, name: "B" };
    const C = { id: 3, name: "C" };

    test("an update is pending until its work settles, and a scope write emits once", async function (assert) {
      const { engine, changes } = controlledEngine({ options: [A, B] });
      const gate = deferred();

      const done = engine.control.update(async (scope) => {
        await gate.promise;
        scope.select(B);
      });

      assert.true(engine.control.pending, "pending while the work runs");
      assert.strictEqual(
        changes.length,
        0,
        "nothing is emitted before the work writes"
      );

      gate.resolve();
      await done;

      assert.false(
        engine.control.pending,
        "no longer pending once the work settles"
      );
      assert.deepEqual(
        changes.map(([value, items]) => [value, items]),
        [[2, B]],
        "the scope write emitted exactly once"
      );
    });

    test("a synchronous work applies its writes without ever becoming pending", function (assert) {
      const { engine, changes } = controlledEngine({ options: [A] });
      let pendingInside;

      engine.control.update((scope) => {
        pendingInside = engine.control.pending;
        scope.select(A);
      });

      assert.false(pendingInside, "never pending, even while the work runs");
      assert.false(engine.control.pending, "not pending afterwards");
      assert.deepEqual(
        changes.map(([value, items]) => [value, items]),
        [[1, A]],
        "the synchronous write still applied"
      );
    });

    test("an update can clear, do nothing, or apply several writes", async function (assert) {
      const single = controlledEngine({ options: [A], value: 1 });
      await single.engine.control.update(async (scope) => scope.clear());
      assert.deepEqual(
        single.changes.map(([value, items]) => [value, items]),
        [[null, null]],
        "a single clear emits null"
      );

      const multi = controlledEngine({
        options: [A, B, C],
        multiple: true,
        value: [1],
      });
      await multi.engine.control.update(async (scope) => scope.clear());
      assert.deepEqual(multi.changes.at(-1)[0], [], "a multi clear emits []");

      const idle = controlledEngine({ options: [A], value: 1 });
      await idle.engine.control.update(async () => {});
      assert.strictEqual(idle.changes.length, 0, "an empty work emits nothing");

      const both = controlledEngine({
        options: [A, B, C],
        multiple: true,
        value: [1],
      });
      await both.engine.control.update(async (scope) => {
        scope.select(B);
        scope.deselect(A);
      });
      assert.deepEqual(
        both.changes.map(([value]) => value),
        [[1, 2], [2]],
        "two writes in one update apply in order"
      );
    });

    test("two writes still apply when a change customization defers or vetoes", async function (assert) {
      const queued = [];
      let mode = "defer";
      customizeSelects((selects) =>
        selects.forAll((spec) =>
          spec.change((next) => {
            if (mode === "defer") {
              queued.push(next);
            }
          })
        )
      );

      const deferring = controlledEngine({
        options: [A, B, C],
        multiple: true,
      });
      let writes = 0;
      await deferring.engine.control.update(async (scope) => {
        scope.select(A);
        writes++;
        scope.select(B);
        writes++;
      });
      assert.strictEqual(writes, 2, "the work ran to the end");
      assert.strictEqual(
        queued.length,
        2,
        "both writes reached the transformer"
      );

      mode = "veto";
      let vetoedScope;
      const vetoing = controlledEngine({ options: [A, B], value: null });
      await vetoing.engine.control.update(async (scope) => {
        vetoedScope = scope;
        scope.select(A);
        assert.true(
          scope.current,
          "a vetoed own write does not read as a parent change"
        );
        scope.select(B);
      });
      assert.strictEqual(
        vetoing.changes.length,
        0,
        "vetoed writes emit nothing"
      );
      assert.false(vetoedScope.current, "the scope ends with its update");
    });

    test("a rejecting or throwing work ends the update and rejects update() with its reason", async function (assert) {
      const { engine } = controlledEngine({ options: [A], value: 1 });
      const failure = new Error("boom");
      const gate = deferred();

      const rejecting = engine.control.update(async () => {
        await gate.promise;
        throw failure;
      });
      const barrier = engine.resolveSelection(engine.value);
      gate.resolve();

      await assert.rejects(
        rejecting,
        /boom/,
        "update() rejects with the reason"
      );
      assert.false(engine.control.pending, "a rejection ends the update");
      assert.strictEqual(
        await barrier,
        undefined,
        "the display barrier fulfils rather than rejecting"
      );

      await assert.rejects(
        engine.control.update(() => {
          throw failure;
        }),
        /boom/,
        "a synchronous throw rejects update() too"
      );
      assert.false(
        engine.control.pending,
        "a synchronous throw leaves nothing pending"
      );
    });

    test("a newer update supersedes the older one", async function (assert) {
      const { engine, changes } = controlledEngine({ options: [A, B] });
      const first = deferred();
      const second = deferred();
      let firstScope;

      const firstDone = engine.control.update(async (scope) => {
        firstScope = scope;
        await first.promise;
        scope.select(A);
      });
      const secondDone = engine.control.update(async (scope) => {
        await second.promise;
        scope.select(B);
      });

      assert.false(firstScope.current, "the older scope is no longer current");

      first.resolve();
      await firstDone;
      assert.true(
        engine.control.pending,
        "the older work finishing leaves the newer update pending"
      );
      assert.strictEqual(
        changes.length,
        0,
        "the superseded write emitted nothing"
      );

      second.resolve();
      await secondDone;
      assert.deepEqual(
        changes.map(([value, items]) => [value, items]),
        [[2, B]],
        "only the newer update wrote"
      );
    });

    test("every selection intent made outside the update supersedes it at once", async function (assert) {
      const intents = {
        "a pick": (engine) => engine.select(B),
        "a re-pick of the held value": (engine) => engine.select(A),
        "a deselect": (engine) => engine.deselect(A),
        "a clear": (engine) => engine.clear(),
        "a control clear": (engine) => engine.control.clear(),
      };

      for (const [name, act] of Object.entries(intents)) {
        const { engine } = controlledEngine({ options: [A, B], value: 1 });
        const gate = deferred();
        let seen;
        const done = engine.control.update(async (scope) => {
          seen = scope;
          await gate.promise;
        });

        act(engine);

        assert.false(seen.current, `${name} supersedes the update`);
        assert.false(engine.control.pending, `${name} ends the pending state`);
        gate.resolve();
        await done;
      }

      const multi = controlledEngine({
        options: [A, B],
        multiple: true,
        value: [1, 2],
      });
      const gate = deferred();
      let multiScope;
      const done = multi.engine.control.update(async (scope) => {
        multiScope = scope;
        await gate.promise;
      });
      multi.engine.deselectLast();
      assert.false(
        multiScope.current,
        "removing the last chip supersedes the update"
      );
      assert.false(
        multi.engine.control.pending,
        "removing the last chip ends the pending state at once"
      );
      gate.resolve();
      await done;

      const empty = controlledEngine({ options: [A] });
      const emptyGate = deferred();
      let emptyScope;
      const emptyDone = empty.engine.control.update(async (scope) => {
        emptyScope = scope;
        await emptyGate.promise;
      });
      empty.engine.control.clear();
      assert.false(
        emptyScope.current,
        "a control clear of an empty select still supersedes"
      );
      assert.strictEqual(empty.changes.length, 0, "and still emits nothing");
      emptyGate.resolve();
      await emptyDone;
    });

    test("a control call made while the update's own change is applied supersedes it", async function (assert) {
      let reentered = false;
      let engineRef;
      const { engine, changes } = controlledEngine({
        options: [A, B, C],
        afterChange: (value) => {
          if (value === 1 && !reentered) {
            reentered = true;
            engineRef.control.select(C);
          }
        },
      });
      engineRef = engine;
      let seen;

      await engine.control.update(async (scope) => {
        seen = scope;
        scope.select(A);
        scope.select(B);
      });

      assert.false(
        seen.current,
        "the reentrant control call superseded the update"
      );
      assert.deepEqual(
        changes.map(([value]) => value),
        [1, 3],
        "the update's later write was refused"
      );
    });

    test("a parent change makes the scope stale, even before any write", async function (assert) {
      const { engine, changes, setValue } = controlledEngine({
        options: [A, B],
        value: 1,
      });
      const gate = deferred();
      let currentAfterParent;

      const done = engine.control.update(async (scope) => {
        await gate.promise;
        currentAfterParent = scope.current;
        scope.select(B);
      });
      setValue(2);
      gate.resolve();
      await done;

      assert.false(
        currentAfterParent,
        "the no-write branch can see it is stale"
      );
      assert.strictEqual(
        changes.length,
        0,
        "a stale scope write emits nothing"
      );

      const multi = controlledEngine({
        options: [A],
        multiple: true,
        value: ["a,b", "c"],
      });
      const multiGate = deferred();
      let multiScope;
      const multiDone = multi.engine.control.update(async (scope) => {
        multiScope = scope;
        await multiGate.promise;
      });
      multi.setValue(["a", "b,c"]);
      assert.false(
        multiScope.current,
        "ids are compared one by one, not as one joined string"
      );
      multiGate.resolve();
      await multiDone;

      const reordered = controlledEngine({
        options: [A, B],
        multiple: true,
        value: [1, 2],
      });
      const reorderGate = deferred();
      let reorderScope;
      const reorderDone = reordered.engine.control.update(async (scope) => {
        reorderScope = scope;
        await reorderGate.promise;
      });
      reordered.setValue([2, 1]);
      assert.false(
        reorderScope.current,
        "a reordered value is a parent change"
      );
      reorderGate.resolve();
      await reorderDone;
    });

    test("an update's own deferred change neither supersedes it nor survives a later supersession", async function (assert) {
      const queued = holdChanges();

      const own = controlledEngine({ options: [A, B] });
      const gate = deferred();
      let ownScope;
      const ownDone = own.engine.control.update(async (scope) => {
        ownScope = scope;
        scope.select(A);
        await gate.promise;
      });
      assert.true(ownScope.current, "its own write does not supersede it");
      gate.resolve();
      await ownDone;
      queued.shift()();
      assert.deepEqual(
        own.changes.map(([value]) => value),
        [1],
        "a deferred change commits after a normal end"
      );

      const stale = controlledEngine({ options: [A, B] });
      const staleGate = deferred();
      const staleDone = stale.engine.control.update(async (scope) => {
        scope.select(A);
        await staleGate.promise;
      });
      stale.engine.select(B);
      const [ownNext, manualNext] = queued.splice(0);
      manualNext();
      ownNext();
      staleGate.resolve();
      await staleDone;
      assert.deepEqual(
        stale.changes.map(([value]) => value),
        [2],
        "a superseded update's queued change never overwrites the newer pick"
      );
    });

    for (const [label, supersede] of [
      ["new interaction intent", (engine) => engine.supersedeUpdate()],
      [
        "an update that writes nothing",
        (engine) => engine.control.update(() => {}),
      ],
    ]) {
      test(`a deferred change of an update superseded by ${label} never commits`, async function (assert) {
        const queued = holdChanges();

        const { engine, changes } = controlledEngine({ options: [A, B] });
        const gate = deferred();
        const done = engine.control.update(async (scope) => {
          scope.select(A);
          await gate.promise;
        });
        await supersede(engine);
        queued.shift()();
        gate.resolve();
        await done;
        assert.deepEqual(
          changes,
          [],
          "the superseded update's write is dropped though nothing newer was proposed"
        );
      });
    }

    test("a deferred change never commits once a newer change exists", async function (assert) {
      const queued = holdChanges();

      const alone = controlledEngine({ options: [A, B] });
      alone.engine.select(A);
      queued.shift()();
      assert.deepEqual(
        alone.changes.map(([value]) => value),
        [1],
        "a late change with no newer pick commits"
      );

      const onSelect = sinon.spy();
      const picks = controlledEngine({ options: [A, B], onSelect });
      picks.engine.select(A);
      picks.engine.select(B);
      const [olderPick, newerPick] = queued.splice(0);
      newerPick();
      olderPick();
      assert.deepEqual(
        picks.changes.map(([value]) => value),
        [2],
        "an older pick's late change does not undo the newer pick"
      );
      assert.deepEqual(
        onSelect.args.map(([values]) => values),
        [2],
        "the dropped pick reports no selection"
      );

      const pending = controlledEngine({ options: [A, B] });
      pending.engine.select(A);
      pending.engine.select(B);
      const [first, second] = queued.splice(0);
      first();
      second();
      assert.deepEqual(
        pending.changes.map(([value]) => value),
        [2],
        "a newer pick still waiting on its own change already outranks an older one"
      );

      const adds = controlledEngine({
        options: [A, B, C],
        multiple: true,
        value: [1],
      });
      adds.engine.select(B);
      adds.engine.select(C);
      const [addB, addC] = queued.splice(0);
      addC();
      addB();
      assert.deepEqual(
        adds.changes.map(([value]) => value),
        [[1, 3]],
        "an older add is neither replayed nor merged into the newer one"
      );

      const destroyed = controlledEngine({ options: [A, B] });
      destroyed.engine.select(A);
      destroy(destroyed.engine);
      queued.shift()();
      assert.deepEqual(
        destroyed.changes,
        [],
        "a select destroyed before the late change commits nothing"
      );
    });

    test("an ended update's deferred change never overwrites a newer pick", async function (assert) {
      const queued = holdChanges();

      const ended = controlledEngine({ options: [A, B] });
      await ended.engine.control.update(async (scope) => {
        scope.select(A);
      });
      ended.engine.select(B);
      const [updateNext, pickNext] = queued.splice(0);
      pickNext();
      updateNext();
      assert.deepEqual(
        ended.changes.map(([value]) => value),
        [2],
        "an ended update's late change does not undo a newer pick"
      );
    });

    test("in a multi-select a manual add drops the async add", async function (assert) {
      const { engine, changes } = controlledEngine({
        options: [A, B, C],
        multiple: true,
        value: [1],
      });
      const gate = deferred();

      const done = engine.control.update(async (scope) => {
        await gate.promise;
        scope.select(C);
      });
      engine.select(B);
      gate.resolve();
      await done;

      assert.deepEqual(
        changes.map(([value]) => value),
        [[1, 2]],
        "only the manual add landed"
      );
    });

    test("destroying the engine releases the display barrier before the work settles", async function (assert) {
      const { engine, changes } = controlledEngine({
        options: [A],
        value: null,
      });
      const gate = deferred();
      let seen;

      const done = engine.control.update(async (scope) => {
        seen = scope;
        await gate.promise;
        scope.select(A);
      });
      const barrier = engine.resolveSelection(engine.value);

      destroy(engine);
      assert.strictEqual(
        await barrier,
        undefined,
        "the barrier fulfils while the work is still blocked"
      );
      assert.false(seen.current, "the scope is dead");

      gate.resolve();
      await done;
      assert.strictEqual(
        changes.length,
        0,
        "a write after destroy emits nothing"
      );
    });

    test("an update keeps writing when the parent declines its change", async function (assert) {
      const emitted = [];
      const engine = new SelectEngine(
        { options: [A, B], value: null },
        { onChange: (nextValue) => emitted.push(nextValue) }
      );

      await engine.control.update(async (scope) => {
        scope.select(A);
        scope.select(B);
      });

      assert.deepEqual(
        emitted,
        [1, 2],
        "a declined change is not mistaken for a parent change"
      );
    });

    test("a locked select ignores direct and control mutations, single or multiple", function (assert) {
      for (const { name, args, mutate } of [
        {
          name: "multi-select",
          args: { options: [A, B, C], multiple: true, value: [1, 2] },
          mutate: (engine) => {
            engine.select(C, { programmatic: true });
            engine.toggle(A);
            engine.deselect(A, { programmatic: true });
            engine.deselectLast();
            engine.clear();
            engine.control.select(C);
            engine.control.deselect(B);
            engine.control.clear();
          },
        },
        {
          name: "single select",
          args: { options: [A, B], value: 1 },
          mutate: (engine) => {
            engine.select(B, { programmatic: true });
            engine.control.deselect(A);
            engine.control.clear();
          },
        },
      ]) {
        const { engine, changes } = controlledEngine({
          ...args,
          locked: () => true,
        });

        mutate(engine);

        assert.strictEqual(
          changes.length,
          0,
          `${name}: a locked select emits no change`
        );
      }
    });

    test("a change deferred by a customization does not commit once the select is locked", function (assert) {
      const queued = holdChanges();

      let locked = false;
      const { engine, changes } = controlledEngine({
        options: [A, B],
        multiple: true,
        locked: () => locked,
      });

      engine.select(A, { programmatic: true });
      assert.strictEqual(
        queued.length,
        1,
        "the customization deferred the change"
      );

      locked = true;
      queued[0]();

      assert.strictEqual(
        changes.length,
        0,
        "the deferred change is dropped because the select locked meanwhile"
      );
    });

    test("scope writes are refused while the select is locked", async function (assert) {
      let locked = false;
      const { engine, changes } = controlledEngine({
        options: [A],
        locked: () => locked,
      });

      await engine.control.update(async (scope) => {
        locked = true;
        scope.select(A);
      });

      assert.strictEqual(
        changes.length,
        0,
        "a locked select takes no scope write"
      );
    });

    test("a control deselect of an item not held, or a clear of nothing, emits nothing", function (assert) {
      const single = controlledEngine({ options: [A, B], value: 1 });
      single.engine.control.deselect(B);
      assert.strictEqual(
        single.changes.length,
        0,
        "deselecting another item is a no-op"
      );

      single.engine.control.deselect(A);
      assert.deepEqual(
        single.changes.map(([value, items]) => [value, items]),
        [[null, null]],
        "deselecting the held item clears"
      );

      const empty = controlledEngine({ options: [A] });
      empty.engine.control.clear();
      assert.strictEqual(
        empty.changes.length,
        0,
        "clearing nothing emits nothing"
      );
    });

    test("settled() waits for an update's work", async function (assert) {
      const { engine } = controlledEngine({ options: [A] });
      const gate = deferred();

      engine.control.update(async (scope) => {
        await gate.promise;
        scope.select(A);
      });

      assert.false(isSettled(), "unsettled while the work is blocked");
      gate.resolve();
      await settled();
      assert.false(engine.control.pending, "settled once the work ended");
    });
  }
);
module(
  "Unit | ui-kit | select | SelectEngine | load customizations",
  function (hooks) {
    setupTest(hooks);

    function clientItems(count) {
      return Array.from({ length: count }, (_, i) => ({
        id: i + 1,
        name: `Item ${i + 1}`,
      }));
    }

    test("a load customization is never consulted for a client source", async function (assert) {
      const spy = sinon.spy((load) => load);
      customizeSelects((selects) => selects.forAll((spec) => spec.load(spy)));
      const engine = new SelectEngine({
        options: [
          { id: 1, name: "Apple" },
          { id: 2, name: "Banana" },
        ],
      });

      engine.buildRows(await engine.loadOptions(engine.loadContext));
      engine.setFilter("a");
      engine.buildRows(await engine.loadOptions(engine.loadContext));
      engine.reload();
      engine.buildRows(await engine.loadOptions(engine.loadContext));

      assert.false(spy.called, "the customization never ran");
    });

    test("a load customization runs once per query, never for a reveal", async function (assert) {
      const contexts = [];
      customizeSelects((selects) =>
        selects.forAll((spec) =>
          spec.load((load, context) => {
            contexts.push(context);
            return load;
          })
        )
      );
      const kind = { scope: "recipe" };
      const instance = { topicId: 7 };
      const engine = new SelectEngine({
        identifier: "load-select",
        kind: "load-kind",
        get kindContext() {
          return kind;
        },
        get instanceContext() {
          return instance;
        },
        load: (_filter, { offset = 0 }) => ({
          options: Array.from({ length: 10 }, (_, i) => ({
            id: offset + i + 1,
            name: `Item ${offset + i + 1}`,
          })),
          hasMore: true,
        }),
      });

      await engine.loadOptions(engine.loadContext);
      assert.strictEqual(contexts.length, 1, "the first query consults it");

      engine.revealMore();
      await engine.loadOptions(engine.loadContext);
      engine.revealMore();
      await engine.loadOptions(engine.loadContext);
      assert.strictEqual(
        contexts.length,
        1,
        "reveals reuse the query's loader"
      );

      engine.setFilter("Item 1");
      await engine.loadOptions(engine.loadContext);
      assert.strictEqual(contexts.length, 2, "a new filter is a new query");
      assert.strictEqual(contexts[1].filter, "Item 1", "with that filter");

      engine.reload();
      await engine.loadOptions(engine.loadContext);
      assert.strictEqual(contexts.length, 3, "a reload is a new query");

      const [first] = contexts;
      assert.strictEqual(first.filter, "", "the first query had no filter");
      assert.strictEqual(
        first.identifier,
        "load-select",
        "identifier is passed"
      );
      assert.strictEqual(first.kind, "load-kind", "kind is passed");
      assert.strictEqual(first.kindContext, kind, "kindContext is passed");
      assert.strictEqual(
        first.instanceContext,
        instance,
        "instanceContext is passed"
      );
      assert.strictEqual(first.control, engine.control, "control is passed");
    });

    test("the loader is resolved and called only after the current task", async function (assert) {
      const calls = [];
      const source = new PagedSource({
        resolveLoad: (filter) => {
          calls.push(["resolve", filter]);
          return (query, { offset }) => {
            calls.push(["load", query, offset]);
            return clientItems(2);
          };
        },
        state: new SelectState(),
        keyOf: (option) => String(option.record.id),
        wrap: (entries) => entries.map((entry) => selectOption(entry)),
      });
      const rows = source.rows({});
      assert.deepEqual(calls, [], "neither callback runs synchronously");
      await Promise.resolve();
      assert.deepEqual(
        calls,
        [
          ["resolve", ""],
          ["load", "", 0],
        ],
        "both run in order when the task yields"
      );
      assert.deepEqual(
        recordsOf(await rows),
        clientItems(2),
        "the deferred source answers normally"
      );
    });

    test("an abandoned first request does not resolve or claim a loader", async function (assert) {
      let resolutions = 0;
      customizeSelects((selects) =>
        selects.forAll((spec) =>
          spec.load((load) => {
            resolutions++;
            return load;
          })
        )
      );
      const engine = new SelectEngine({ load: () => clientItems(2) });
      const abort = new AbortController();
      const abandoned = engine.loadOptions(engine.loadContext, {
        signal: abort.signal,
      });
      abort.abort();
      await abandoned;
      assert.strictEqual(
        resolutions,
        0,
        "abandoning before the microtask never resolves the loader"
      );
      assert.deepEqual(
        recordsOf(await engine.loadOptions(engine.loadContext)),
        clientItems(2),
        "the replacement request still loads"
      );
      assert.strictEqual(
        resolutions,
        1,
        "only the replacement claims a loader"
      );
    });

    test("an in-flight abort keeps the same loader through retry and reveals", async function (assert) {
      let resolutions = 0;
      let release;
      const offsets = [];
      customizeSelects((selects) =>
        selects.forAll((spec) =>
          spec.load(() => {
            resolutions++;
            const prefix = resolutions;
            return (_filter, { offset }) => {
              offsets.push(offset);
              const page = {
                options: [{ id: offset + 1, name: `Source ${prefix}` }],
                hasMore: true,
              };
              return offsets.length === 1
                ? new Promise((resolve) => {
                    release = () => resolve(page);
                  })
                : page;
            };
          })
        )
      );
      const engine = new SelectEngine({ load: () => [] });
      const abort = new AbortController();
      const abandoned = engine.loadOptions(engine.loadContext, {
        signal: abort.signal,
      });
      await Promise.resolve();
      abort.abort();
      release();
      await abandoned;
      const retry = await engine.loadOptions(engine.loadContext);
      assert.strictEqual(
        retry[0].record.name,
        "Source 1",
        "retry uses the original closure"
      );
      engine.revealMore();
      const revealed = await engine.loadOptions(engine.loadContext);
      assert.deepEqual(
        offsets,
        [0, 0, 1],
        "retry starts at zero and reveal advances"
      );
      assert.true(
        revealed.every((option) => option.record.name === "Source 1"),
        "reveals keep the same source"
      );
      assert.strictEqual(
        resolutions,
        1,
        "an abort after start does not unpin the loader"
      );
      engine.control.reload();
      assert.strictEqual(
        (await engine.loadOptions(engine.loadContext))[0].record.name,
        "Source 2",
        "reload resolves a new closure"
      );
    });

    test("control.reload keeps a pending update and does nothing once destroyed", async function (assert) {
      let release;
      let scope;
      const changes = [];
      const engine = new SelectEngine(
        { options: clientItems(2) },
        { onChange: (value) => changes.push(value) }
      );
      const done = engine.control.update(async (currentScope) => {
        scope = currentScope;
        await new Promise((resolve) => {
          release = resolve;
        });
        currentScope.select(clientItems(2)[1]);
      });
      const previous = engine.loadContext;
      engine.control.reload();
      assert.notStrictEqual(
        engine.loadContext,
        previous,
        "reload starts a new query"
      );
      assert.true(scope.current, "reload leaves update authority intact");
      assert.true(engine.control.pending, "the update is still pending");
      assert.false("reload" in scope, "reload is not a selection-scope verb");
      release();
      await done;
      assert.deepEqual(
        changes,
        [2],
        "the update can still select after reload"
      );
      destroy(engine);
      const destroyedContext = engine.loadContext;
      engine.control.reload();
      assert.strictEqual(
        engine.loadContext,
        destroyedContext,
        "a destroyed control cannot start another query"
      );
    });

    test("a load customization must return a function", async function (assert) {
      customizeSelects((selects) =>
        selects.forAll((spec) => spec.load(() => null))
      );
      const engine = new SelectEngine({ load: () => [] });
      await assert.rejects(
        engine.loadOptions(engine.loadContext),
        /load customization must return a function/i,
        "invalid results have a development assertion"
      );
    });
  }
);
module(
  "Unit | ui-kit | select | SelectEngine | update signal",
  function (hooks) {
    setupTest(hooks);

    const A = { id: 1, name: "A" };
    const B = { id: 2, name: "B" };

    /** Starts a blocked update and returns its signal and release. */
    function blockedUpdate(engine, work = () => {}) {
      const gate = deferred();
      let signal;
      const done = engine.control.update(async (scope) => {
        signal = scope.signal;
        await gate.promise;
        work(scope);
      });
      return { signal, release: () => gate.resolve(), done };
    }

    test("work receives a live signal, synchronous or not", async function (assert) {
      const { engine } = controlledEngine({ options: [A] });
      let syncSignal;
      engine.control.update((scope) => {
        syncSignal = scope.signal;
        assert.false(scope.signal?.aborted, "live while synchronous work runs");
      });
      assert.true(syncSignal instanceof AbortSignal, "a real AbortSignal");

      const { signal, release, done } = blockedUpdate(engine);
      assert.true(signal instanceof AbortSignal);
      assert.false(signal?.aborted, "live while asynchronous work runs");
      release();
      await done;
    });

    test("a newer update aborts the older one's signal", async function (assert) {
      const { engine } = controlledEngine({ options: [A, B] });
      const first = blockedUpdate(engine);
      const second = blockedUpdate(engine);

      assert.true(first.signal?.aborted, "the superseded work is cancelled");
      assert.strictEqual(
        first.signal?.reason?.name,
        "AbortError",
        "with the reason fetch-style consumers recognise"
      );
      assert.false(second.signal?.aborted, "the current work is not");

      first.release();
      second.release();
      await Promise.all([first.done, second.done]);
    });

    test("selection intent from outside the update aborts its signal", async function (assert) {
      const { engine } = controlledEngine({ options: [A, B], value: 1 });
      const pending = blockedUpdate(engine);

      engine.select(B);

      assert.true(pending.signal?.aborted);
      pending.release();
      await pending.done;
    });

    test("the update's own writes do not abort its signal", async function (assert) {
      const { engine } = controlledEngine({
        options: [A, B],
        multiple: true,
        value: [],
      });
      let signal;
      const gate = deferred();
      let abortedAfterWrite;
      const done = engine.control.update(async (scope) => {
        signal = scope.signal;
        scope.select(A);
        abortedAfterWrite = scope.signal?.aborted;
        await gate.promise;
        scope.select(B);
      });

      assert.false(abortedAfterWrite, "a write keeps the work alive");
      assert.false(signal?.aborted);
      gate.resolve();
      await done;
    });

    test("control.reload does not abort a pending update", async function (assert) {
      const { engine } = controlledEngine({ options: [A] });
      const pending = blockedUpdate(engine);

      engine.control.reload();

      assert.false(pending.signal?.aborted);
      pending.release();
      await pending.done;
    });

    test("destroying the select aborts the signal of pending work", async function (assert) {
      const { engine } = controlledEngine({ options: [A] });
      const pending = blockedUpdate(engine);

      destroy(engine);
      pending.release();
      await settled();

      assert.true(pending.signal?.aborted, "teardown cancels the work");
      await pending.done;
    });

    test("abort listeners can stop work and cannot write through the revoked scope", async function (assert) {
      for (const cancel of [
        (engine) => engine.control.update(() => {}),
        (engine) => engine.control.select(B),
        (engine) => destroy(engine),
      ]) {
        const { engine, changes } = controlledEngine({ options: [A, B] });
        const gate = deferred();
        let reason;
        let aborts = 0;
        const done = engine.control
          .update(async (scope) => {
            scope.signal?.addEventListener("abort", () => {
              aborts++;
              reason = scope.signal.reason;
              assert.false(
                scope.current,
                "authority is revoked before notifying work"
              );
              scope.select(A);
              gate.reject(reason);
            });
            await gate.promise;
          })
          .catch((error) => error);

        assert.false(isSettled(), "pending work holds its test waiter");
        cancel(engine);
        await settled();
        assert.strictEqual(aborts, 1, "the consumer is notified once");
        assert.strictEqual(
          reason?.name,
          "AbortError",
          "cancellation has an AbortError reason"
        );
        assert.false(
          changes.some(([value]) => value === 1),
          "the abort listener cannot commit"
        );
        assert.strictEqual(
          await done,
          reason,
          "work rejection reaches the update caller"
        );
        await settled();
        assert.true(
          isSettled(),
          "cancelled work releases its test waiter when it settles"
        );
      }
    });

    test("no-change external intent still aborts, including while locked", async function (assert) {
      for (const locked of [false, true]) {
        for (const intent of [
          (control) => control.select(A),
          (control) => control.selectMany([]),
          (control) => control.selectMany([B]),
          (control) => control.deselect(B),
          (control) => control.clear(),
        ]) {
          const { engine } = controlledEngine({
            options: [A, B],
            multiple: true,
            value: [1],
            maximum: 1,
            locked: () => locked,
          });
          const gate = deferred();
          let signal;
          const done = engine.control.update(async (scope) => {
            signal = scope.signal;
            await gate.promise;
          });

          intent(engine.control);
          assert.true(
            signal?.aborted,
            `external intent aborts when locked=${locked}`
          );
          assert.strictEqual(
            signal?.reason?.name,
            "AbortError",
            "external intent uses AbortError"
          );
          gate.resolve();
          await done;
        }
      }
    });

    test("all own verbs keep the signal live across an await and while locked", async function (assert) {
      let locked = false;
      const { engine, changes } = controlledEngine({
        options: [A, B],
        multiple: true,
        value: [1],
        locked: () => locked,
      });

      await engine.control.update(async (scope) => {
        const signal = scope.signal;
        await Promise.resolve();
        for (const lock of [true, false]) {
          locked = lock;
          scope.select(B);
          scope.deselect(A);
          scope.selectMany([A, B]);
          scope.clear();
          assert.strictEqual(
            scope.signal,
            signal,
            "the signal stays stable after suspension"
          );
          assert.false(signal?.aborted, "own writes keep the signal live");
          assert.true(scope.current, "own writes keep their authority");
          const expectedChanges = lock ? 0 : 4;
          assert.strictEqual(
            changes.length,
            expectedChanges,
            "only unlocked writes emit changes"
          );
        }
        assert.deepEqual(
          engine.control.value,
          [],
          "unlocked writes take effect"
        );
      });
    });

    test("reading a temporarily stale scope does not cancel its work", async function (assert) {
      const { engine, setValue, changes } = controlledEngine({
        options: [A, B],
        value: 1,
      });
      const gate = deferred();
      let scope;
      const done = engine.control.update(async (updateScope) => {
        scope = updateScope;
        await gate.promise;
        scope.select(B);
      });

      setValue(2);
      assert.false(scope.current, "the parent can make the scope stale");
      assert.false(
        scope.signal?.aborted,
        "a pure current read does not cancel work"
      );
      setValue(1);
      assert.true(
        scope.current,
        "returning to the owned value restores authority"
      );
      assert.false(
        scope.signal?.aborted,
        "the restored scope still has a live signal"
      );
      gate.resolve();
      await done;
      assert.deepEqual(
        changes.map(([value, items]) => [value, items]),
        [[2, B]],
        "the restored scope can commit"
      );
    });

    test("supersession cancels synchronous work before it returns", async function (assert) {
      for (const cancel of [
        (engine) => engine.control.update(() => {}),
        (engine) => engine.control.clear(),
      ]) {
        const { engine } = controlledEngine({ options: [A] });
        await engine.control.update((scope) => {
          assert.false(scope.signal?.aborted, "synchronous work starts live");
          cancel(engine);
          assert.true(
            scope.signal?.aborted,
            "cancellation does not require pending async work"
          );
          assert.strictEqual(
            scope.signal?.reason?.name,
            "AbortError",
            "synchronous cancellation uses AbortError"
          );
        });
      }
    });
  }
);
