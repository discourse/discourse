/**
 * Merges engine argument objects, later ones winning, the way a spread would but keeping
 * getters as getters. A spread reads each getter once, which turns a live argument such as
 * `get value() { return state.value; }` into the value it had at the time.
 *
 * @param sources - The argument objects, lowest precedence first.
 * @returns One argument object whose getters still read live.
 */
export function mergeArgs<T extends object>(
  ...sources: ReadonlyArray<Partial<T> | null | undefined>
): T {
  const descriptors: PropertyDescriptorMap = {};
  for (const source of sources) {
    Object.assign(descriptors, Object.getOwnPropertyDescriptors(source ?? {}));
  }
  return Object.defineProperties({}, descriptors) as T;
}
