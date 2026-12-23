import { module, test } from "qunit";
import promiseWithResolvers from "discourse/lib/promise-with-resolvers";

module("Unit | Lib | promiseWithResolvers", function () {
  test("resolves the promise with the value given to resolve", async function (assert) {
    const { promise, resolve } = promiseWithResolvers();

    resolve("done");

    assert.strictEqual(await promise, "done");
  });

  test("rejects the promise with the reason given to reject", async function (assert) {
    const { promise, reject } = promiseWithResolvers();
    const reason = new Error("failed");

    reject(reason);

    await assert.rejects(promise, (error) => error === reason);
  });

  test("hands out a new promise on each call", function (assert) {
    const first = promiseWithResolvers();
    const second = promiseWithResolvers();

    assert.notStrictEqual(first.promise, second.promise);
  });

  test("works on browsers without Promise.withResolvers", async function (assert) {
    const descriptor = Object.getOwnPropertyDescriptor(
      Promise,
      "withResolvers"
    );
    delete Promise.withResolvers;

    try {
      const { promise, resolve } = promiseWithResolvers();
      resolve("done");

      assert.strictEqual(await promise, "done");
    } finally {
      if (descriptor) {
        Object.defineProperty(Promise, "withResolvers", descriptor);
      }
    }
  });
});
