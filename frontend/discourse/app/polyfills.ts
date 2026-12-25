/**
 * Polyfills for features that some supported browsers lack. `app.js` imports
 * this module first, so core, plugins and themes can use the features as if
 * they were native. Remove a polyfill once every supported browser has its
 * feature.
 */

/**
 * Adds `Promise.withResolvers`, which Safari only has from 17.4, when the
 * browser lacks it. Like the native method, it builds the promise with the
 * class it is called on, so subclasses get promises of their own class.
 */
export function polyfillPromiseWithResolvers(): void {
  if (typeof Promise.withResolvers === "function") {
    return;
  }

  Object.defineProperty(Promise, "withResolvers", {
    configurable: true,
    enumerable: false,
    writable: true,
    value: function withResolvers<T>(
      this: PromiseConstructor
    ): PromiseWithResolvers<T> {
      let resolve!: PromiseWithResolvers<T>["resolve"];
      let reject!: PromiseWithResolvers<T>["reject"];

      const promise = new this<T>((resolveFn, rejectFn) => {
        resolve = resolveFn;
        reject = rejectFn;
      });

      return { promise, resolve, reject };
    },
  });
}

polyfillPromiseWithResolvers();
