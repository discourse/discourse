import { module, test } from "qunit";
import { polyfillPromiseWithResolvers } from "discourse/polyfills";

/**
 * Runs `callback` while `Promise.withResolvers` is missing, as on Safari
 * before 17.4, and puts the native method back afterwards.
 *
 * @param {Function} callback - The code to run without the native method.
 */
async function withoutNativeWithResolvers(callback) {
  const descriptor = Object.getOwnPropertyDescriptor(Promise, "withResolvers");
  delete Promise.withResolvers;

  try {
    await callback();
  } finally {
    delete Promise.withResolvers;
    if (descriptor) {
      Object.defineProperty(Promise, "withResolvers", descriptor);
    }
  }
}

module("Unit | Polyfills | Promise.withResolvers", function () {
  test("keeps the native method when the browser has one", function (assert) {
    const native = Promise.withResolvers;

    polyfillPromiseWithResolvers();

    assert.strictEqual(Promise.withResolvers, native);
  });

  test("adds a method that resolves the promise it hands out", async function (assert) {
    await withoutNativeWithResolvers(async () => {
      polyfillPromiseWithResolvers();
      const { promise, resolve } = Promise.withResolvers();

      resolve("done");

      assert.strictEqual(await promise, "done");
    });
  });

  test("adds a method that rejects the promise it hands out", async function (assert) {
    await withoutNativeWithResolvers(async () => {
      polyfillPromiseWithResolvers();
      const { promise, reject } = Promise.withResolvers();
      const reason = new Error("failed");

      reject(reason);

      await assert.rejects(promise, (error) => error === reason);
    });
  });

  test("adds the method as a non-enumerable property, like the native one", async function (assert) {
    await withoutNativeWithResolvers(() => {
      polyfillPromiseWithResolvers();

      assert.deepEqual(
        Object.getOwnPropertyDescriptor(Promise, "withResolvers"),
        {
          value: Promise.withResolvers,
          writable: true,
          enumerable: false,
          configurable: true,
        }
      );
    });
  });

  test("builds a promise of the class it is called on", async function (assert) {
    await withoutNativeWithResolvers(() => {
      polyfillPromiseWithResolvers();

      class Gadget extends Promise {}
      const { promise } = Gadget.withResolvers();

      assert.true(promise instanceof Gadget);
    });
  });
});
