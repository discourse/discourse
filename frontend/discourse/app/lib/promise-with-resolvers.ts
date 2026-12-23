/** A promise together with the functions that settle it. */
export interface PromiseWithResolvers<T> {
  promise: Promise<T>;
  resolve: (value: T | PromiseLike<T>) => void;
  reject: (reason?: unknown) => void;
}

/**
 * Creates a promise and hands out the functions that settle it, so code
 * outside the promise's executor can resolve or reject it later.
 *
 * It behaves like the native `Promise.withResolvers()`. Use this helper
 * instead, because the native method needs Safari 17.4 and Discourse still
 * supports older versions.
 *
 * @returns The new promise with its `resolve` and `reject` functions.
 */
export default function promiseWithResolvers<
  T = void,
>(): PromiseWithResolvers<T> {
  let resolve!: PromiseWithResolvers<T>["resolve"];
  let reject!: PromiseWithResolvers<T>["reject"];

  const promise = new Promise<T>((resolveFn, rejectFn) => {
    resolve = resolveFn;
    reject = rejectFn;
  });

  return { promise, resolve, reject };
}
