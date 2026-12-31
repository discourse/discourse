import { run } from "@ember/runloop";
import { settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import { BatchedLookup } from "discourse/lib/batched-lookup";
import { MultiCache } from "discourse/lib/multi-cache";

module("Unit | Utils | batched-lookup", function (hooks) {
  let requests, lookup;

  hooks.beforeEach(() => {
    requests = [];
    lookup = new BatchedLookup(
      (ids) =>
        new Promise((resolve, reject) => {
          requests.push({ ids, resolve, reject });
        })
    );
  });

  test("keys asked for in one run loop share one request", async (assert) => {
    let first, second;
    run(() => {
      first = lookup.fetch([10, 20]);
      second = lookup.fetch([10, 30]);
    });

    assert.strictEqual(requests.length, 1, "one request for both lookups");
    assert.deepEqual(requests[0].ids, [10, 20, 30]);

    requests[0].resolve(
      new Map([
        [10, "foo"],
        [20, "bar"],
        [30, "baz"],
      ])
    );

    const firstResult = await first;
    assert.strictEqual(firstResult.constructor, Map, "response is a Map");
    assert.deepEqual(
      [...firstResult],
      [
        [10, "foo"],
        [20, "bar"],
      ],
      "each lookup gets only its own keys"
    );
    assert.deepEqual(
      [...(await second)],
      [
        [10, "foo"],
        [30, "baz"],
      ]
    );
  });

  test("lookups in separate run loops send separate requests", async (assert) => {
    run(() => lookup.fetch([10]));
    run(() => lookup.fetch([20]));

    assert.deepEqual(
      requests.map((request) => request.ids),
      [[10], [20]]
    );
  });

  test("a pending request is shared", async (assert) => {
    let first, second;
    run(() => (first = lookup.fetch([10])));
    run(() => (second = lookup.fetch([10])));

    assert.strictEqual(requests.length, 1, "the second lookup waits on it");
    assert.false(Boolean(lookup.hadTooManyCalls()));

    requests[0].resolve(new Map([[10, "foo"]]));

    for (const response of [first, second]) {
      assert.strictEqual((await response).get(10), "foo");
    }
  });

  test("a settled answer is forgotten", async (assert) => {
    let response;
    run(() => (response = lookup.fetch([10])));
    requests[0].resolve(new Map([[10, "foo"]]));
    await response;

    run(() => (response = lookup.fetch([10])));

    assert.strictEqual(requests.length, 2, "the second lookup asks again");
    assert.deepEqual(requests[1].ids, [10]);
  });

  test("a key the source leaves out has no value", async (assert) => {
    let response;
    run(() => (response = lookup.fetch([10, 20])));
    requests[0].resolve(new Map([[10, "foo"]]));

    const result = await response;
    assert.strictEqual(result.size, 2);
    assert.strictEqual(result.get(20), undefined);
  });

  test("a failure rejects every lookup in the batch, and the next one asks again", async (assert) => {
    let first, second;
    run(() => {
      first = lookup.fetch([10]);
      second = lookup.fetch([20]);
    });
    requests[0].reject(new Error("failed"));

    await assert.rejects(first, /failed/);
    await assert.rejects(second, /failed/);

    run(() => lookup.fetch([10]));
    assert.strictEqual(requests.length, 2);
    assert.deepEqual(requests[1].ids, [10]);
  });

  test("two batches within a second count as too many calls", async (assert) => {
    run(() => lookup.fetch([10]));
    run(() => lookup.fetch([20]));

    assert.true(Boolean(lookup.hadTooManyCalls()));
  });

  test("reset cancels a send that hasn't gone out", async (assert) => {
    run(() => {
      lookup.fetch([10]);
      lookup.reset();
    });

    assert.strictEqual(requests.length, 0);
  });

  test("a request that settles after reset doesn't affect later lookups", async (assert) => {
    let beforeReset;
    run(() => (beforeReset = lookup.fetch([10])));
    lookup.reset();
    run(() => lookup.fetch([10]));
    assert.strictEqual(requests.length, 2, "reset forgets the pending key");

    requests[0].resolve(new Map([[10, "old"]]));
    await beforeReset;
    await settled();

    let response;
    run(() => (response = lookup.fetch([10])));
    assert.strictEqual(
      requests.length,
      2,
      "the request made after reset is still shared"
    );

    requests[1].resolve(new Map([[10, "new"]]));
    assert.strictEqual((await response).get(10), "new");
  });

  test("the old name and path give the same class", function (assert) {
    assert.strictEqual(MultiCache, BatchedLookup);
  });
});
