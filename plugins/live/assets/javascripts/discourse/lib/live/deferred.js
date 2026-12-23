/**
 * Creates a promise together with the function that resolves it, like
 * `Promise.withResolvers()`, which Safari only has from 17.4.
 *
 * @returns {{ promise: Promise, resolve: Function }} The promise and its resolver.
 */
export default function deferred() {
  let resolve;
  const promise = new Promise((settle) => (resolve = settle));
  return { promise, resolve };
}
