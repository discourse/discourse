import { createCache, getValue } from "@glimmer/tracking/primitives/cache";
import { trackedObject } from "@ember/reactive/collections";
import { waitUntil } from "@ember/test-helpers";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import { extendSelects } from "discourse/tests/helpers/ui-kit/select/select-extension-helpers";
import SelectEngine, {
  selectOption,
} from "discourse/ui-kit/select/select-engine";

/** The cap these tests opt into with `maxLoaded`. */
const MAX_RENDERED = 200;

/** `length` rows named after their ids, which start after `offset`. */
function pageOf(offset, length) {
  return Array.from({ length }, (_, i) => ({
    id: offset + i + 1,
    name: `Item ${offset + i + 1}`,
  }));
}

function clientItems(count) {
  return pageOf(0, count);
}

/**
 * A fake server source that records every call's offset/limit so the tests can assert the
 * raw cursor advances independently of the deduped accumulator.
 *
 * @param page - `(offset, limit) => records | { options, total?, hasMore? }` for one page.
 */
function recordingLoad(page) {
  const calls = [];
  const load = (filter, opts = {}) => {
    calls.push({ filter, offset: opts.offset, limit: opts.limit });
    return Promise.resolve(page(opts.offset ?? 0, opts.limit));
  };
  return { load, calls };
}

module("Unit | ui-kit | select | SelectEngine | reveal", function (hooks) {
  setupTest(hooks);

  module("client source", function () {
    test("the whole filtered client list renders, after a filter change and after reload", function (assert) {
      const engine = new SelectEngine({ options: clientItems(5000) });

      engine.setFilter("Item");
      assert.strictEqual(
        engine.filteredOptions.length,
        5000,
        "a filter matching every row keeps the full list, not a bounded window"
      );
      engine.reload();
      assert.strictEqual(
        engine.loadOptions(engine.loadContext).length,
        5000,
        "a reload keeps the full list"
      );
    });

    test("filteredOptions is frozen and cannot corrupt the source", function (assert) {
      // `readonly` is erased at runtime. Copying alone is not enough either: @cached returns
      // the same array to every reader in a render, so a mutable copy could still be spliced
      // out from under the engine.
      const items = clientItems(5);
      const engine = new SelectEngine({ options: items });

      assert.true(
        Array.isArray(engine.filteredOptions),
        "the displayed projection exists"
      );
      assert.true(
        Object.isFrozen(engine.filteredOptions),
        "the projection is frozen"
      );
      assert.throws(
        () => engine.filteredOptions.splice(0, 1),
        TypeError,
        "mutating it fails loudly rather than corrupting state"
      );
      assert.strictEqual(items.length, 5, "the consumer's array is untouched");
      assert.strictEqual(
        engine.loadOptions(engine.loadContext).length,
        5,
        "the engine still sees every item"
      );
    });

    test("a client list of any length renders whole and never reveals or caps", function (assert) {
      for (const count of [3, 5000]) {
        const engine = new SelectEngine({ options: clientItems(count) });

        assert.false(
          engine.canRevealMore,
          `${count}: a fully-rendered client list has nothing left to reveal`
        );
        assert.false(
          engine.revealMore(),
          `${count}: revealMore is an inert no-op for a client source`
        );
        assert.strictEqual(
          engine.loadOptions(engine.loadContext).length,
          count,
          `${count}: the rendered set is the whole list, unchanged by the no-op reveal`
        );
        assert.false(
          engine.atCapWithMore,
          `${count}: no client cap means the narrow hint never fires`
        );
      }
    });

    test("counts and displayed membership follow the filter independently of loading", function (assert) {
      const engine = new SelectEngine({ options: clientItems(5000) });

      assert.strictEqual(engine.total, 5000, "the whole client list");

      // Narrowing to a single match must re-derive from the live filter. An implementation
      // that stashed the count in an untracked field during loadOptions would still say 5000.
      engine.setFilter("Item 4242");

      assert.strictEqual(
        engine.total,
        1,
        "re-derived live from the filter, not a stale snapshot"
      );
      assert.strictEqual(
        engine.loadedCount,
        1,
        "loadedCount shares the displayed population"
      );
      assert.strictEqual(
        engine.loadOptions(engine.loadContext).length,
        5000,
        "the loader still carries the complete corpus"
      );
      assert.false(
        engine.atCapWithMore,
        "a single match is never the narrow hint"
      );
      assert.false(engine.canRevealMore, "nothing left to reveal");
      assert.strictEqual(
        engine.filteredOptions.length,
        1,
        "the rendered set narrows with the filter"
      );
    });

    test("a client reveal leaves loadContext identity intact; a new filter invalidates it", function (assert) {
      const engine = new SelectEngine({ options: clientItems(5000) });

      const before = engine.loadContext;
      engine.revealMore();

      assert.strictEqual(
        before,
        engine.loadContext,
        "a client source has no reveal cursor, so the inert reveal cannot re-key the context"
      );

      engine.setFilter("Item 1");
      assert.notStrictEqual(
        before,
        engine.loadContext,
        "a new filter still invalidates the context DAsyncContent watches"
      );
    });

    test("loadOptions and loadContext follow the live items thunk, never a buffered copy", function (assert) {
      // A tracked source, so replacing the array actually invalidates the @cached reads — a
      // plain variable reassignment would not, which is the point of the reactivity net.
      const source = trackedObject({ options: clientItems(3) });
      const engine = new SelectEngine({ options: () => source.options });

      const before = engine.loadContext;
      assert.strictEqual(
        engine.loadOptions(before).length,
        3,
        "the initial live corpus"
      );

      source.options = clientItems(7);

      assert.notStrictEqual(
        before,
        engine.loadContext,
        "a changed source invalidates the context so the list re-fetches"
      );
      assert.strictEqual(
        engine.loadOptions(engine.loadContext).length,
        7,
        "loadOptions reflects the live thunk — a buffered copy of the options would still report 3"
      );
    });
  });

  module("server source", function () {
    test("fetches the first page with offset 0 and no assumed limit", async function (assert) {
      const { load, calls } = recordingLoad((offset) =>
        clientItems(30).map((i) => ({ ...i, id: offset + i.id }))
      );
      const engine = new SelectEngine({ load });

      await engine.loadOptions(engine.loadContext);

      assert.deepEqual(
        calls.map((c) => c.offset),
        [0],
        "one page fetched, from the start"
      );
      assert.strictEqual(
        calls[0].limit,
        undefined,
        "page size is discovered from the response, not assumed"
      );
    });

    test("unwraps the { options, total } shape before returning", async function (assert) {
      const { load } = recordingLoad(() => ({
        options: clientItems(10),
        total: 900,
      }));
      const engine = new SelectEngine({ load });

      const result = await engine.loadOptions(engine.loadContext);

      assert.true(Array.isArray(result), "an array reaches the render path");
      assert.strictEqual(result.length, 10);
      assert.strictEqual(engine.total, 900, "the reported total is exposed");
    });

    test("still accepts a bare array response", async function (assert) {
      // A caller may pass no request; reading opts.signal unguarded would throw.
      const { load } = recordingLoad(() => clientItems(10));
      const engine = new SelectEngine({ load });

      const result = await engine.loadOptions(engine.loadContext);

      assert.deepEqual(
        result.map((i) => i.record.id),
        clientItems(10).map((i) => i.id)
      );
    });

    test("the raw cursor advances by page length even when dedup collapses rows", async function (assert) {
      // Every page overlaps the previous by half. The accumulator therefore grows by 5 per
      // page while the cursor must still advance by the full 10, or the source is asked for
      // the same rows forever.
      const { load, calls } = recordingLoad((offset) => ({
        options: Array.from({ length: 10 }, (_, i) => {
          const id = offset + i + 1 - (offset > 0 ? 5 : 0);
          return { id, name: `Item ${id}` };
        }),
        hasMore: true,
      }));
      const engine = new SelectEngine({ load });

      await engine.loadOptions(engine.loadContext);
      engine.revealMore();
      await engine.loadOptions(engine.loadContext);
      engine.revealMore();
      const result = await engine.loadOptions(engine.loadContext);

      assert.deepEqual(
        calls.map((c) => c.offset),
        [0, 10, 20],
        "the cursor tracks rows fetched, not rows kept"
      );

      const ids = result.map((i) => i.record.id);
      assert.deepEqual(
        ids,
        [...new Set(ids)],
        "the accumulator never yields a duplicate key"
      );
    });

    test("appends across reveals instead of replacing", async function (assert) {
      const { load } = recordingLoad((offset) => ({
        options: pageOf(offset, 10),
        hasMore: true,
      }));
      const engine = new SelectEngine({ load });

      await engine.loadOptions(engine.loadContext);
      engine.revealMore();
      const result = await engine.loadOptions(engine.loadContext);

      assert.strictEqual(result.length, 20, "both pages are present");
      assert.strictEqual(
        result[0].record.id,
        1,
        "the first page is still at the top"
      );
      assert.strictEqual(
        result[19].record.id,
        20,
        "the second page is appended"
      );
    });

    test("caps the rows shown, not just the decision to fetch", async function (assert) {
      // 60-row pages: the accumulator reaches 180 (under the cap, so another page is
      // fetched) and that page would take it to 240.
      const { load, calls } = recordingLoad((offset) => ({
        options: pageOf(offset, 60),
        hasMore: true,
      }));
      const engine = new SelectEngine({ load, maxLoaded: MAX_RENDERED });

      let result;
      for (let i = 0; i < 6; i++) {
        result = await engine.loadOptions(engine.loadContext);
        engine.revealMore();
      }

      assert.strictEqual(
        engine.listInputs(result, engine.filter).length,
        MAX_RENDERED,
        "an over-long final page is trimmed to the cap"
      );
      assert.strictEqual(calls.length, 4, "no page is asked for past the cap");
    });

    test("the cap hint respects a reported total", async function (assert) {
      // Pinned at the cap AND the total says that is everything: no more exist, so the
      // "narrow your search" hint would be a lie.
      const { load } = recordingLoad((offset) => ({
        options: pageOf(offset, 50),
        total: MAX_RENDERED,
      }));
      const engine = new SelectEngine({ load, maxLoaded: MAX_RENDERED });

      for (let i = 0; i < 6; i++) {
        await engine.loadOptions(engine.loadContext);
        engine.revealMore();
      }

      assert.false(
        engine.atCapWithMore,
        "no hint when the cap is exactly the reported total"
      );
    });

    test("serverPending becomes true reactively when a reveal starts", async function (assert) {
      // Guards the aria-busy path: a consumer that already read pending must be invalidated.
      const { load } = recordingLoad((offset) => ({
        options: pageOf(offset, 10),
        hasMore: true,
      }));
      const engine = new SelectEngine({ load });
      const pending = createCache(() => engine.serverPending);

      await engine.loadOptions(engine.loadContext);
      assert.false(getValue(pending), "settled after the first page");

      assert.true(engine.revealMore(), "the reveal is accepted");
      assert.true(
        getValue(pending),
        "pending flips on from the reveal alone, before loadOptions is called"
      );

      await engine.loadOptions(engine.loadContext);
      assert.false(getValue(pending), "cleared once the page lands");
    });

    test("a reveal accepted before the cap is lowered still settles", async function (assert) {
      let maxLoaded = 50;
      const { load, calls } = recordingLoad((offset) => ({
        options: pageOf(offset, 10),
        hasMore: true,
      }));
      const engine = new SelectEngine({
        load,
        get maxLoaded() {
          return maxLoaded;
        },
      });

      await engine.loadOptions(engine.loadContext);
      assert.true(engine.revealMore(), "the reveal is accepted");
      maxLoaded = 10;
      const loaded = await engine.loadOptions(engine.loadContext);

      assert.strictEqual(calls.length, 2, "the accepted page still loads");
      assert.false(engine.serverPending, "nothing is left pending");
      assert.strictEqual(
        engine.listInputs(loaded, engine.filter).length,
        10,
        "the lowered cap hides the new page"
      );
      assert.true(engine.atCapWithMore, "and says more exist");
    });

    test("a client source is never reported as pending", function (assert) {
      const engine = new SelectEngine({ options: clientItems(5000) });

      assert.false(engine.serverPending, "no server, nothing in flight");
    });

    test("paging stops the moment a page stops declaring more", async function (assert) {
      // The second page is as long as the first, so only the declaration ends paging.
      const { load } = recordingLoad((offset) => ({
        options: pageOf(offset, 10),
        hasMore: offset === 0,
      }));
      const engine = new SelectEngine({ load });

      await engine.loadOptions(engine.loadContext);
      assert.true(engine.revealMore(), "the first page declared more");
      await engine.loadOptions(engine.loadContext);

      assert.false(engine.canRevealMore, "exhausted, so the sentinel is off");
      assert.false(engine.atCapWithMore, "no narrow hint when nothing is left");
    });

    test("reaching the reported total marks the source exhausted", async function (assert) {
      const { load } = recordingLoad((offset) => ({
        options: pageOf(offset, 10),
        total: 20,
      }));
      const engine = new SelectEngine({ load });

      await engine.loadOptions(engine.loadContext);
      engine.revealMore();
      await engine.loadOptions(engine.loadContext);

      assert.false(engine.canRevealMore, "the whole set has been loaded");
    });

    test("a total reported once still holds for pages that leave it out", async function (assert) {
      const { load, calls } = recordingLoad((offset) => ({
        options: pageOf(offset, 10),
        ...(offset === 0 ? { total: 30 } : {}),
      }));
      const engine = new SelectEngine({ load });

      await engine.loadOptions(engine.loadContext);
      engine.revealMore();
      await engine.loadOptions(engine.loadContext);

      assert.strictEqual(engine.total, 30, "the first page's total stands");
      assert.true(engine.canRevealMore, "ten more were promised");
      engine.revealMore();
      await engine.loadOptions(engine.loadContext);
      assert.strictEqual(calls.length, 3, "the third page is asked for");
      assert.false(engine.canRevealMore, "the promised thirty are loaded");
    });

    test("a filter change or a reload discards the accumulated pages", async function (assert) {
      for (const [name, act] of [
        ["a new search", (engine) => engine.setFilter("new search")],
        ["a reload", (engine) => engine.reload()],
      ]) {
        const { load, calls } = recordingLoad((offset) => ({
          options: pageOf(offset, 10),
          hasMore: true,
        }));
        const engine = new SelectEngine({ load });

        await engine.loadOptions(engine.loadContext);
        engine.revealMore();
        const accumulated = await engine.loadOptions(engine.loadContext);
        assert.strictEqual(
          accumulated.length,
          20,
          `${name}: two pages accumulated`
        );

        act(engine);
        const result = await engine.loadOptions(engine.loadContext);

        assert.strictEqual(
          calls.at(-1).offset,
          0,
          `${name}: re-pages from the start`
        );
        assert.strictEqual(
          result.length,
          10,
          `${name}: the stale accumulation is dropped`
        );
      }
    });

    test("an aborted signal stops paging without corrupting the accumulator", async function (assert) {
      const controller = new AbortController();
      const { load } = recordingLoad((offset) => {
        if (offset > 0) {
          controller.abort();
        }
        return {
          options: pageOf(offset, 10),
          hasMore: true,
        };
      });
      const engine = new SelectEngine({ load });

      await engine.loadOptions(engine.loadContext, {
        signal: controller.signal,
      });
      engine.revealMore();
      const result = await engine.loadOptions(engine.loadContext, {
        signal: controller.signal,
      });

      assert.true(Array.isArray(result), "an array is still returned");
      const ids = result.map((i) => i.record.id);
      assert.deepEqual(ids, [...new Set(ids)], "no duplicated rows");

      assert.true(
        engine.serverPending,
        "an aborted reveal is still owed, not finished"
      );
      await engine.loadOptions(engine.loadContext);
      assert.false(engine.serverPending, "the next request answers it");
      assert.true(engine.canRevealMore, "and paging goes on");
    });

    test("revealMore refuses while a page is already in flight", async function (assert) {
      // The sentinel and any future keyboard caller can both fire for the same reveal, so
      // the guard lives here rather than in each caller.
      let release;
      const gate = new Promise((resolve) => (release = resolve));
      const { load, calls } = recordingLoad(() =>
        gate.then(() => clientItems(10))
      );
      const engine = new SelectEngine({ load });

      const pending = engine.loadOptions(engine.loadContext);
      assert.false(
        engine.revealMore(),
        "refuses to queue a second page mid-flight"
      );

      release();
      await pending;

      assert.strictEqual(calls.length, 1, "only one page was ever requested");
    });

    test("a fresh engine is pending until its first page lands", async function (assert) {
      const engine = new SelectEngine({ load: () => Promise.resolve([]) });

      assert.true(engine.serverPending, "the first page is owed");
      assert.true(engine.awaitingQueryResults, "so Enter waits for it");
      await engine.loadOptions(engine.loadContext);
      assert.false(engine.serverPending, "it landed");
    });

    test("a filter change marks the list as reloading", async function (assert) {
      // aria-busy must engage for a filter-driven reload too, not only a reveal — the
      // resolved list stays mounted via @retainWhileReloading while it refetches.
      const { load } = recordingLoad(() => clientItems(10));
      const engine = new SelectEngine({ load });

      await engine.loadOptions(engine.loadContext);
      assert.false(engine.serverPending, "settled");

      engine.setFilter("abc");
      assert.true(engine.serverPending, "a new query is a pending reload");

      await engine.loadOptions(engine.loadContext);
      assert.false(engine.serverPending, "settled again");
    });

    test("a reveal that rejects clears the pending state", async function (assert) {
      // Rejecting the FIRST load proves little: a fresh engine is deliberately not pending,
      // so `false` afterwards is the starting value, not a transition. This establishes
      // pending is genuinely true first.
      let fail = false;
      const engine = new SelectEngine({
        load: () =>
          fail
            ? Promise.reject(new Error("boom"))
            : Promise.resolve({ options: clientItems(10), hasMore: true }),
      });

      await engine.loadOptions(engine.loadContext);
      assert.false(engine.serverPending, "settled after the first page");

      fail = true;
      assert.true(engine.revealMore(), "the reveal is accepted");
      assert.true(
        engine.serverPending,
        "pending while the reveal is in flight"
      );

      await engine.loadOptions(engine.loadContext).catch(() => {});

      assert.false(
        engine.serverPending,
        "a failed reveal is not still in flight"
      );
    });

    test("duplicate rows neither end a source nor strand rows its total promised", async function (assert) {
      // A real paginated source can serve a duplicate-heavy page and still have more after
      // it, even though zero new rows is how an offset-ignoring source is detected. And with
      // pages that overlap by 5, the raw cursor reaches 20 after two pages while only 15
      // distinct rows have accumulated, so comparing the cursor to the total would declare
      // exhaustion 5 rows early.
      for (const [name, ids] of [
        [
          "a fully duplicated page",
          [
            [1, 2, 3, 4, 5, 6, 7, 8, 9, 10],
            [1, 2, 3, 4, 5, 6, 7, 8, 9, 10],
            [11, 12, 13, 14, 15, 16, 17, 18, 19, 20],
          ],
        ],
        [
          "overlapping pages",
          [
            [1, 2, 3, 4, 5, 6, 7, 8, 9, 10],
            [6, 7, 8, 9, 10, 11, 12, 13, 14, 15],
            [11, 12, 13, 14, 15, 16, 17, 18, 19, 20],
          ],
        ],
      ]) {
        let call = 0;
        const load = () =>
          Promise.resolve({
            options: ids[Math.min(call++, ids.length - 1)].map((id) => ({
              id,
              name: `Item ${id}`,
            })),
            total: 20,
          });
        const engine = new SelectEngine({ load });

        let result = [];
        for (let i = 0; i < 12; i++) {
          result = await engine.loadOptions(engine.loadContext);
          if (!engine.revealMore()) {
            break;
          }
        }

        assert.strictEqual(
          result.length,
          20,
          `${name}: every row the total promised is reachable`
        );
      }
    });

    test("a failed load keeps failing rather than yielding an empty list", async function (assert) {
      // Marking a failed context as settled would let the next call hand back the empty
      // accumulator, so DAsyncContent would swap the error block (and its retry action)
      // for the empty state.
      let calls = 0;
      const engine = new SelectEngine({
        load: () => {
          calls++;
          return Promise.reject(new Error("boom"));
        },
      });

      engine.setFilter("q");
      await engine.loadOptions(engine.loadContext).catch(() => {});

      let secondRejected = false;
      await engine.loadOptions(engine.loadContext).then(
        () => {},
        () => (secondRejected = true)
      );

      assert.true(
        secondRejected,
        "the failure is not swallowed into an empty result"
      );
      assert.strictEqual(
        calls,
        2,
        "the source was asked again, not short-circuited"
      );
    });
  });

  module("hasMore vs total", function () {
    test("a source that declares completeness is fetched once and sized by its rows", async function (assert) {
      // A source that declares no more pages, by silence or `hasMore: false`, is fetched once and
      // sized by its rows.
      for (const [name, response, size] of [
        ["silence", () => clientItems(10), 10],
        [
          "an explicit hasMore:false",
          (offset) => ({ options: pageOf(offset, 50), hasMore: false }),
          50,
        ],
        [
          "hasMore:false on one row",
          () => ({ options: [{ id: 1, name: "only" }], hasMore: false }),
          1,
        ],
        ["an empty bare response", () => [], 0],
      ]) {
        const { load, calls } = recordingLoad(response);
        const engine = new SelectEngine({ load });

        for (let i = 0; i < 6; i++) {
          await engine.loadOptions(engine.loadContext);
          if (!engine.revealMore()) {
            break;
          }
        }

        assert.false(engine.canRevealMore, `${name}: ends the paging`);
        assert.false(
          engine.revealMore(),
          `${name}: further reveals are refused`
        );
        assert.strictEqual(
          calls.length,
          1,
          `${name}: no speculative refetch at all`
        );
        assert.strictEqual(
          engine.total,
          size,
          `${name}: what it returned is taken as the whole set`
        );
      }
    });

    test("hasMore:true keeps a SHORT page revealable", async function (assert) {
      // A source that DB-pages 20 and returns 18 survivors after permission filtering is
      // not exhausted, but page shape alone cannot tell that from a genuine last page.
      const { load } = recordingLoad((offset) =>
        offset === 0
          ? { options: pageOf(0, 20), hasMore: true }
          : { options: pageOf(offset, 18), hasMore: true }
      );
      const engine = new SelectEngine({ load });

      await engine.loadOptions(engine.loadContext);
      assert.true(engine.revealMore(), "the first reveal is accepted");
      await engine.loadOptions(engine.loadContext);

      assert.true(
        engine.canRevealMore,
        "a short page the source declares non-final stays revealable"
      );
    });

    test("the barren-page brake stops a source that claims more forever and never sizes the set", async function (assert) {
      // A source that ignores offset and always claims hasMore must stop, and must not size the set
      // from where it stopped.
      const { load, calls } = recordingLoad(() => ({
        options: clientItems(20),
        hasMore: true,
      }));
      const engine = new SelectEngine({ load });

      for (let i = 0; i < 8; i++) {
        await engine.loadOptions(engine.loadContext);
        if (!engine.revealMore()) {
          break;
        }
      }

      assert.false(engine.canRevealMore, "the brake still stops it");
      assert.strictEqual(
        calls.length,
        3,
        "the brake stopped it after the first barren page"
      );
      assert.strictEqual(
        engine.total,
        undefined,
        "but it says nothing about how many results exist"
      );
    });

    test("hasMore:true never pages past a reported total", async function (assert) {
      // The other safety clause: a source cannot claim more rows than it said exist.
      const { load, calls } = recordingLoad((offset) => ({
        options: pageOf(offset, 10),
        total: 20,
        hasMore: true,
      }));
      const engine = new SelectEngine({ load });

      for (let i = 0; i < 8; i++) {
        await engine.loadOptions(engine.loadContext);
        if (!engine.revealMore()) {
          break;
        }
      }

      assert.false(engine.canRevealMore, "the reported total is a ceiling");
      assert.strictEqual(calls.length, 2, "two pages reach the total");
    });

    test("a response overshooting the cap hints and reports no total", async function (assert) {
      // A source handing over more than the cap in one response has its tail discarded,
      // whether it declared completeness by staying silent or with hasMore:false. Rows were
      // dropped, so the count is NOT a truthful set size and the user must be told the list
      // is clipped rather than get exactly 200 rows with no hint, no total and no sentinel.
      for (const [name, response] of [
        ["hasMore:false", () => ({ options: pageOf(0, 300), hasMore: false })],
        ["a bare array", () => pageOf(0, 250)],
      ]) {
        const { load } = recordingLoad(response);
        const engine = new SelectEngine({ load, maxLoaded: MAX_RENDERED });

        const result = await engine.loadOptions(engine.loadContext);

        assert.strictEqual(
          engine.listInputs(result, engine.filter).length,
          MAX_RENDERED,
          `${name}: the render stays capped`
        );
        assert.false(
          engine.canRevealMore,
          `${name}: there is no second page to ask for`
        );
        assert.true(
          engine.atCapWithMore,
          `${name}: discarded rows are surfaced rather than silently dropped`
        );
        assert.strictEqual(
          engine.total,
          undefined,
          `${name}: truncation withdraws the derived set size`
        );
      }
    });

    test("a declared-complete page outranks a larger reported total", async function (assert) {
      // "99 matched, you may see 5, no more pages" is a legitimate permission-filtered
      // shape. Letting the reported total win claims a sixth option that does not exist.
      const { load } = recordingLoad(() => ({
        options: pageOf(0, 5),
        total: 99,
        hasMore: false,
      }));
      const engine = new SelectEngine({ load });

      await engine.loadOptions(engine.loadContext);

      assert.strictEqual(
        engine.total,
        5,
        "the set size describes navigable options, not matched rows"
      );
    });

    test("a response that loses no row at the cap is complete, not clipped", async function (assert) {
      // Truncation must mean "a row we did not already hold was discarded at the cap", not
      // "the page was longer than the room left". A bare page whose 200th row is the last one
      // pushed discards nothing, and neither does a tail of 50 rows repeating ids already
      // held. A "keep typing to narrow" hint here would be a lie.
      for (const [name, response] of [
        [
          "a bare page landing exactly on the cap",
          () => pageOf(0, MAX_RENDERED),
        ],
        [
          "an overflow tail of duplicates",
          () => ({
            options: [
              ...pageOf(0, MAX_RENDERED),
              ...pageOf(0, 50).map((item) => ({ ...item })),
            ],
            hasMore: false,
          }),
        ],
      ]) {
        const { load } = recordingLoad(response);
        const engine = new SelectEngine({ load, maxLoaded: MAX_RENDERED });

        const result = await engine.loadOptions(engine.loadContext);

        assert.strictEqual(
          result.length,
          MAX_RENDERED,
          `${name}: every row is mounted`
        );
        assert.false(
          engine.atCapWithMore,
          `${name}: nothing was dropped, so no hint`
        );
        assert.strictEqual(
          engine.total,
          MAX_RENDERED,
          `${name}: completeness still sizes the set`
        );
      }
    });

    test("the derived total counts deduped rows, not the raw cursor", async function (assert) {
      // Overlapping pages make the raw cursor outrun the accumulator. Completeness bounds
      // the set at what is actually navigable, so the derived total must come from the
      // deduped rows — 15 distinct ids served as two 10-row pages overlapping by 5.
      const pages = [
        [1, 2, 3, 4, 5, 6, 7, 8, 9, 10],
        [6, 7, 8, 9, 10, 11, 12, 13, 14, 15],
      ];
      let call = 0;
      const load = () =>
        Promise.resolve({
          options: pages[Math.min(call++, pages.length - 1)].map((id) => ({
            id,
            name: `Item ${id}`,
          })),
          hasMore: call < pages.length,
        });
      const engine = new SelectEngine({ load });

      for (let i = 0; i < 6; i++) {
        await engine.loadOptions(engine.loadContext);
        if (!engine.revealMore()) {
          break;
        }
      }

      assert.strictEqual(
        engine.total,
        15,
        "the set size is the distinct rows held, not the pages consumed"
      );
    });

    test("a new query drops the previous query's declared completeness", async function (assert) {
      const { load } = recordingLoad((offset) => ({
        options: pageOf(offset, 6),
        hasMore: false,
      }));
      const engine = new SelectEngine({ load });

      await engine.loadOptions(engine.loadContext);
      assert.strictEqual(engine.total, 6, "settled and complete");

      engine.setFilter("q");
      assert.strictEqual(
        engine.total,
        undefined,
        "a new filter knows nothing about its own result count yet"
      );

      await engine.loadOptions(engine.loadContext);
      assert.strictEqual(engine.total, 6, "the new query settles complete too");

      engine.reload();
      assert.strictEqual(
        engine.total,
        undefined,
        "reload() clears it as well as a filter change"
      );
    });
  });
});

module(
  "Unit | ui-kit | select | SelectEngine | visible-growth brake",
  function (hooks) {
    setupTest(hooks);

    function hideRows(predicate) {
      extendSelects((selects) =>
        selects.forAll((spec) =>
          spec.content((options) =>
            options.filter(({ record }) => !predicate(record))
          )
        )
      );
    }

    /** A ten-row paging source whose rows past the first page are all hidden. */
    function barrenSource(extra = {}) {
      const { load, calls } = recordingLoad((offset) => ({
        options: pageOf(offset, 10),
        hasMore: true,
        ...extra,
      }));
      hideRows((item) => item.id > 10);
      return { engine: new SelectEngine({ load }), calls };
    }

    /** Pages until a reveal is refused; false when six reveals all went through. */
    async function pageUntilRefused(engine) {
      for (let i = 0; i < 6; i++) {
        const { revealed } = await settleBuildAndReveal(engine);
        if (!revealed) {
          return true;
        }
      }
      return false;
    }

    /** Loads, renders the settled rows, then asks for more, as the listbox does. */
    async function settleBuildAndReveal(engine) {
      const rows = await engine.loadOptions(engine.loadContext);
      const descriptors = engine.buildRows(rows);
      return { revealed: engine.revealMore(), descriptors };
    }

    test("two reveals with no visible growth stop paging", async function (assert) {
      const { engine, calls } = barrenSource();

      const results = [];
      for (let i = 0; i < 6; i++) {
        const { revealed } = await settleBuildAndReveal(engine);
        results.push(revealed);
        if (!revealed) {
          break;
        }
      }

      assert.deepEqual(
        results,
        [true, true, false],
        "the second barren reveal is refused"
      );
      assert.strictEqual(calls.length, 3, "three loads, then no more");
      assert.false(engine.canRevealMore, "paging stays stopped");
    });

    test("a single barren reveal is tolerated and growth keeps paging", async function (assert) {
      const { load, calls } = recordingLoad((offset) => ({
        options: pageOf(offset, 10),
        hasMore: offset < 40,
      }));
      // Every page keeps half its rows, except the second, which loses all of them.
      hideRows((item) => (item.id > 10 && item.id <= 20) || item.id % 2 === 0);
      const engine = new SelectEngine({ load });

      for (let i = 0; i < 8; i++) {
        const { revealed } = await settleBuildAndReveal(engine);
        if (!revealed) {
          break;
        }
      }

      assert.strictEqual(
        calls.length,
        5,
        "paging runs until the source itself is done"
      );
    });

    test("a new filter or a reload pages again after the brake trips", async function (assert) {
      const { engine, calls } = barrenSource();

      assert.true(await pageUntilRefused(engine), "the brake tripped");

      engine.setFilter("Item");
      const afterFilter = await settleBuildAndReveal(engine);
      assert.true(afterFilter.revealed, "a new query can reveal again");
      assert.strictEqual(
        calls.at(-1).offset,
        0,
        "and it started over from the first page"
      );

      assert.true(
        await pageUntilRefused(engine),
        "the brake trips again for that query"
      );

      engine.reload();
      const afterReload = await settleBuildAndReveal(engine);
      assert.true(afterReload.revealed, "a reload can reveal again");
    });

    test("a tripped brake sizes the set by the rows shown", async function (assert) {
      const { engine } = barrenSource({ total: 100 });

      await pageUntilRefused(engine);
      const descriptors = engine.buildRows(
        await engine.loadOptions(engine.loadContext)
      );

      assert.strictEqual(
        engine.total,
        undefined,
        "the declared total no longer describes what can be reached"
      );
      assert.strictEqual(descriptors.length, 10, "ten rows are shown");
      assert.true(
        descriptors.every((descriptor) => descriptor.setSize === 10),
        "and the set is exactly those rows"
      );
    });

    test("reveals without a build in between never trip the brake", async function (assert) {
      const { engine, calls } = barrenSource();

      for (let i = 0; i < 5; i++) {
        await engine.loadOptions(engine.loadContext);
        engine.revealMore();
      }

      assert.true(
        calls.length >= 5,
        `nothing was measured, so nothing stopped paging (${calls.length})`
      );
    });

    test("a render of the rows from before a reveal settled is not a measurement", async function (assert) {
      const { load, calls } = recordingLoad((offset) => ({
        options: pageOf(offset, 10),
        hasMore: true,
      }));
      const engine = new SelectEngine({ load });

      const firstPage = await engine.loadOptions(engine.loadContext);
      engine.buildRows(firstPage);
      const results = [];
      for (let i = 0; i < 4; i++) {
        results.push(engine.revealMore());
        await engine.loadOptions(engine.loadContext);
        // The list can re-render rows it already had after a request clears and before the new
        // rows arrive. Such a render shows nothing about the page that just landed.
        engine.buildRows(firstPage);
      }

      assert.deepEqual(
        results,
        [true, true, true, true],
        "a growing list is never braked by a stale render"
      );
      assert.strictEqual(calls.length, 5, "every reveal loaded a page");
    });

    test("rows kept on screen during a pending client filter keep their own size", async function (assert) {
      const items = [
        { id: 1, name: "Apple red" },
        { id: 2, name: "Apple green" },
        { id: 3, name: "Cherry" },
      ];
      extendSelects((selects) =>
        selects.forAll((spec) => spec.content((rows) => rows.slice(0, 1)))
      );
      const engine = new SelectEngine({ options: items });
      engine.setFilter("Apple");
      const retained = await engine.loadOptions(engine.loadContext);
      engine.setFilter("");

      assert.strictEqual(
        engine.total,
        3,
        "the source already answers the new query"
      );
      assert.deepEqual(
        engine.buildRows(retained).map((row) => row.setSize),
        [1],
        "the rows still shown describe their own set"
      );
    });

    test("visible growth clears a barren streak", async function (assert) {
      extendSelects((selects) =>
        selects.forAll((spec) =>
          spec.content((options) =>
            options.filter(({ record }) => record.id === 1 || record.id === 3)
          )
        )
      );
      const engine = new SelectEngine({
        load: (_filter, { offset }) => ({
          options: [{ id: offset + 1, name: `Item ${offset + 1}` }],
          hasMore: true,
        }),
      });
      const reveals = [];
      for (let i = 0; i < 5; i++) {
        engine.buildRows(await engine.loadOptions(engine.loadContext));
        reveals.push(engine.revealMore());
      }
      assert.deepEqual(
        reveals,
        [true, true, true, true, false],
        "growth separates two barren streaks, each tolerating one reveal"
      );
    });
  }
);

module(
  "Unit | ui-kit | select | SelectEngine | sticky leading accounting",
  function (hooks) {
    setupTest(hooks);

    test("hoisting source options preserves the declared asynchronous total", async function (assert) {
      const engine = new SelectEngine({
        load: () => ({
          options: [
            selectOption({ id: 1, name: "Action" }, { position: "sticky" }),
            { id: 2, name: "Result" },
          ],
          total: 100,
          hasMore: true,
        }),
        noneOption: true,
        extraOptions: () => [
          selectOption(
            { id: "special", name: "Special" },
            { position: "sticky" }
          ),
        ],
      });
      const rows = engine.buildRows(
        await engine.loadOptions(engine.loadContext)
      );
      assert.deepEqual(
        rows.map((row) => row.flags.sticky),
        [true, true, false, false],
        "the sticky options lead"
      );
      assert.deepEqual(
        rows.map((row) => row.setSize),
        [102, 102, 102, 102],
        "hoisted source rows count once alongside true specials and none"
      );
      assert.deepEqual(
        rows.map((row) => row.posInSet),
        [1, 2, 3, 4],
        "loaded positions remain contiguous"
      );
    });

    test("server pages containing only sticky actions still make visible progress", async function (assert) {
      const engine = new SelectEngine({
        load: (_filter, { offset }) => ({
          options: [
            selectOption(
              { id: offset, name: `Action ${offset}` },
              { position: "sticky" }
            ),
          ],
          hasMore: true,
        }),
      });
      for (let page = 0; page < 4; page++) {
        engine.buildRows(await engine.loadOptions(engine.loadContext));
        assert.true(
          engine.canRevealMore,
          `page ${page} is visible growth before hoisting`
        );
        assert.true(engine.revealMore(), `page ${page} permits another reveal`);
      }
    });
  }
);

module(
  "Unit | ui-kit | select | SelectEngine | uncapped server source",
  function (hooks) {
    setupTest(hooks);

    test("keeps paging past 200 rows when no maxLoaded is set", async function (assert) {
      const { load } = recordingLoad((offset) => ({
        options: pageOf(offset, 60),
        hasMore: true,
      }));
      const engine = new SelectEngine({ load });

      let result;
      for (let i = 0; i < 6; i++) {
        result = await engine.loadOptions(engine.loadContext);
        if (i < 5) {
          engine.revealMore();
        }
      }

      assert.strictEqual(
        result.length,
        360,
        "six 60-row pages accumulate with no ceiling"
      );
      assert.true(
        engine.canRevealMore,
        "the source still declares more, so another reveal is allowed"
      );
      assert.false(engine.atCapWithMore, "no narrow hint without a cap");
    });

    test("keeps every row of a single response over 200 rows", async function (assert) {
      const { load } = recordingLoad(() => pageOf(0, 250));
      const engine = new SelectEngine({ load });

      const result = await engine.loadOptions(engine.loadContext);

      assert.strictEqual(result.length, 250, "no row is discarded");
      assert.false(engine.atCapWithMore, "nothing was clipped");
      assert.strictEqual(engine.total, 250, "the set is sized by every row");
    });

    test("maxLoaded restores the cap and the narrow hint", async function (assert) {
      const { load } = recordingLoad((offset) => ({
        options: pageOf(offset, 60),
        hasMore: true,
      }));
      const engine = new SelectEngine({ load, maxLoaded: 120 });

      let result;
      for (let i = 0; i < 4; i++) {
        result = await engine.loadOptions(engine.loadContext);
        engine.revealMore();
      }

      assert.strictEqual(result.length, 120, "paging stops at maxLoaded");
      assert.false(engine.canRevealMore, "no reveal past the cap");
      assert.true(engine.atCapWithMore, "the narrow hint shows at the cap");
    });

    test("hands a page's cursor to the next request", async function (assert) {
      const cursors = [];
      const load = (_filter, opts = {}) => {
        cursors.push(opts.cursor);
        const index = cursors.length;
        return Promise.resolve({
          options: pageOf((index - 1) * 10, 10),
          hasMore: true,
          cursor: `after-${index}`,
        });
      };
      const engine = new SelectEngine({ load });

      await engine.loadOptions(engine.loadContext);
      engine.revealMore();
      await engine.loadOptions(engine.loadContext);
      engine.revealMore();
      await engine.loadOptions(engine.loadContext);

      assert.deepEqual(
        cursors,
        [undefined, "after-1", "after-2"],
        "each request receives the cursor the previous page returned"
      );
    });

    test("a new filter and a reload start without a cursor and at page 1", async function (assert) {
      const cursors = [];
      const pages = [];
      const load = (_filter, opts = {}) => {
        cursors.push(opts.cursor);
        pages.push(opts.page);
        return Promise.resolve({
          options: pageOf(cursors.length * 10, 10),
          hasMore: true,
          cursor: `after-${cursors.length}`,
        });
      };
      const engine = new SelectEngine({ load });

      await engine.loadOptions(engine.loadContext);
      engine.revealMore();
      await engine.loadOptions(engine.loadContext);

      engine.setFilter("q");
      await engine.loadOptions(engine.loadContext);

      engine.reload();
      await engine.loadOptions(engine.loadContext);

      assert.deepEqual(
        cursors,
        [undefined, "after-1", undefined, undefined],
        "a new query and a reload never resume the previous query's cursor"
      );
      assert.deepEqual(pages, [1, 2, 1, 1], "a new query starts again");
    });

    test("the retry of a failed page keeps its cursor and its page number", async function (assert) {
      const cursors = [];
      const pages = [];
      const load = (_filter, opts = {}) => {
        cursors.push(opts.cursor);
        pages.push(opts.page);
        if (cursors.length === 2) {
          return Promise.reject(new Error("offline"));
        }
        return Promise.resolve({
          options: pageOf(cursors.length * 10, 10),
          hasMore: true,
          cursor: `after-${cursors.length}`,
        });
      };
      const engine = new SelectEngine({ load });

      await engine.loadOptions(engine.loadContext);
      engine.revealMore();
      await assert.rejects(engine.loadOptions(engine.loadContext), /offline/);

      assert.true(engine.revealMore(), "the failed reveal can be retried");
      await engine.loadOptions(engine.loadContext);

      assert.deepEqual(
        cursors,
        [undefined, "after-1", "after-1"],
        "the retry resumes from the page that last succeeded"
      );
      assert.deepEqual(pages, [1, 2, 2], "a failure is not counted");
    });

    test("opts.page numbers settled pages from 1, barren ones included", async function (assert) {
      const pages = [];
      const load = (_filter, opts = {}) => {
        pages.push(opts.page);
        // The second page repeats the first, so it adds nothing but still settles.
        const offset = pages.length === 2 ? 0 : (pages.length - 1) * 10;
        return Promise.resolve({ options: pageOf(offset, 10), hasMore: true });
      };
      const engine = new SelectEngine({ load });

      await engine.loadOptions(engine.loadContext);
      engine.revealMore();
      await engine.loadOptions(engine.loadContext);
      engine.revealMore();
      await engine.loadOptions(engine.loadContext);

      assert.deepEqual(pages, [1, 2, 3], "each settled page advances by one");
    });

    test("opts.page repeats for a re-ask after an aborted page", async function (assert) {
      const pages = [];
      let release;
      const load = (_filter, opts = {}) => {
        pages.push(opts.page);
        if (pages.length === 2) {
          return new Promise((resolve) => (release = resolve));
        }
        return Promise.resolve({
          options: pageOf(pages.length * 10, 10),
          hasMore: true,
        });
      };
      const engine = new SelectEngine({ load });

      await engine.loadOptions(engine.loadContext);
      engine.revealMore();
      const controller = new AbortController();
      const aborted = engine.loadOptions(engine.loadContext, {
        signal: controller.signal,
      });
      for (let tick = 0; !release && tick < 50; tick++) {
        await Promise.resolve();
      }
      controller.abort();
      await engine.loadOptions(engine.loadContext);
      release({ options: pageOf(10, 10), hasMore: true });
      await aborted;
      engine.revealMore();
      await engine.loadOptions(engine.loadContext);

      assert.deepEqual(
        pages,
        [1, 2, 2, 3],
        "the aborted page is asked again under its number, and its late answer is not counted"
      );
    });

    test("opts.page ignores a superseded query's late page", async function (assert) {
      const pages = [];
      let release;
      const load = (filter, opts = {}) => {
        pages.push(opts.page);
        if (!filter) {
          return new Promise((resolve) => (release = resolve));
        }
        return Promise.resolve({
          options: pageOf(pages.length * 10, 10),
          hasMore: true,
        });
      };
      const engine = new SelectEngine({ load });

      const stale = engine.loadOptions(engine.loadContext);
      for (let tick = 0; !release && tick < 50; tick++) {
        await Promise.resolve();
      }
      engine.setFilter("current");
      await engine.loadOptions(engine.loadContext);
      release({ options: pageOf(0, 10), hasMore: true });
      await stale;
      engine.revealMore();
      await engine.loadOptions(engine.loadContext);

      assert.deepEqual(
        pages,
        [1, 1, 2],
        "only the current query's pages count"
      );
    });

    /**
     * A loader whose `held`-th call answers only when released, for requests abandoned in
     * flight. Every other call answers its page at once.
     */
    function heldLoad(held) {
      const pages = [];
      const gate = {};
      const load = (_filter, opts = {}) => {
        pages.push(opts.page);
        const response = {
          options: pageOf((opts.page - 1) * 10, 10),
          hasMore: true,
        };
        if (pages.length === held) {
          return new Promise(
            (resolve) => (gate.release = () => resolve(response))
          );
        }
        return Promise.resolve(response);
      };
      return { load, pages, gate };
    }

    /** Aborts the held request once the loader has received it. */
    async function abandon(engine, gate) {
      const controller = new AbortController();
      const request = engine.loadOptions(engine.loadContext, {
        signal: controller.signal,
      });
      for (let tick = 0; !gate.release && tick < 50; tick++) {
        await Promise.resolve();
      }
      controller.abort();
      // Wrapped so awaiting the helper does not wait for the held request itself.
      return { request };
    }

    test("an abandoned request that settles last leaves paging open", async function (assert) {
      const { load, pages, gate } = heldLoad(2);
      const engine = new SelectEngine({ load });

      await engine.loadOptions(engine.loadContext);
      engine.revealMore();
      const { request: abandoned } = await abandon(engine, gate);
      await engine.loadOptions(engine.loadContext);
      engine.revealMore();
      await engine.loadOptions(engine.loadContext);
      gate.release();
      await abandoned;

      assert.deepEqual(pages, [1, 2, 2, 3], "the retry and a later page ran");
      assert.true(
        engine.canRevealMore,
        "the late answer does not mark the list as loading again"
      );
      assert.true(engine.revealMore(), "another page can be revealed");
    });

    test("an abandoned first request that settles last leaves paging open", async function (assert) {
      const { load, gate } = heldLoad(1);
      const engine = new SelectEngine({ load });

      const { request: abandoned } = await abandon(engine, gate);
      await engine.loadOptions(engine.loadContext);
      gate.release();
      await abandoned;

      assert.true(engine.canRevealMore, "the retried first page counts");
    });

    test("two requests for the same page accept it once", async function (assert) {
      const offsets = [];
      const answers = [];
      const engine = new SelectEngine({
        load: (filter, { offset = 0 }) => {
          offsets.push(offset);
          return new Promise((resolve) =>
            answers.push(() =>
              resolve({ options: pageOf(offset, 10), hasMore: true })
            )
          );
        },
      });

      const headless = engine.loadOptions(engine.loadContext);
      const listed = engine.loadOptions(engine.loadContext, {
        signal: new AbortController().signal,
      });
      await waitUntil(() => answers.length === 2);
      answers.forEach((answer) => answer());
      await Promise.all([headless, listed]);
      assert.strictEqual(engine.loadedCount, 10, "one page is loaded");

      engine.revealMore();
      const next = engine.loadOptions(engine.loadContext, {
        signal: new AbortController().signal,
      });
      await waitUntil(() => answers.length === 3);
      assert.deepEqual(offsets, [0, 0, 10], "the next page follows the first");
      answers[2]();
      await next;
    });

    test("an abandoned reveal stays owed until the list asks for it again", async function (assert) {
      const { load, pages, gate } = heldLoad(2);
      const engine = new SelectEngine({ load });

      await engine.loadOptions(engine.loadContext);
      engine.revealMore();
      const { request: abandoned } = await abandon(engine, gate);
      gate.release();
      await abandoned;

      assert.true(engine.serverPending, "the abandoned page is still owed");
      assert.false(engine.canRevealMore, "so no further reveal starts");
      await engine.loadOptions(engine.loadContext);
      assert.deepEqual(pages, [1, 2, 2], "the next request asks for it again");
      assert.false(engine.serverPending);
    });

    test("de-duplicates each row once, not once per later page", async function (assert) {
      let keyReads = 0;
      const countedPage = (offset) =>
        Array.from({ length: 10 }, (_, i) => ({
          get id() {
            keyReads++;
            return offset + i + 1;
          },
          name: `Item ${offset + i + 1}`,
        }));
      const { load } = recordingLoad((offset) => ({
        options: countedPage(offset),
        hasMore: true,
      }));
      const engine = new SelectEngine({ load });

      for (let i = 0; i < 10; i++) {
        await engine.loadOptions(engine.loadContext);
        engine.revealMore();
      }

      assert.true(
        keyReads <= 200,
        `100 rows over 10 pages read their key ${keyReads} times; re-keying every held row on each page would read it at least 550 times`
      );
    });
  }
);
