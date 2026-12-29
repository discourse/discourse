import { DEBUG } from "@glimmer/env";
import { debounce, type Timer } from "@ember/runloop";
import { isRailsTesting, isTesting } from "discourse/lib/environment";

const QUNIT_WAIT_MS = 0;
// Long enough to merge browser-driven keystrokes and to let a slow CI browser
// finish rendering before a debounced callback reads the layout.
const RAILS_TESTING_WAIT_MS = 100;

let useRealDelaysInTests = false;

/**
 * Runs `callback` without collapsing QUnit waits to {@link QUNIT_WAIT_MS}.
 * Intended for fake-clock tests that assert on pending debounce ordering.
 * The callback must be synchronous; the override resets when it returns.
 */
export function withRealDebounceDelaysInTests<T>(callback: () => T): T {
  if (!DEBUG || !isTesting()) {
    return callback();
  }

  const previous = useRealDelaysInTests;
  useRealDelaysInTests = true;
  try {
    return callback();
  } finally {
    useRealDelaysInTests = previous;
  }
}

/**
 * Debounces a function on the run loop, exactly like Ember's `debounce`.
 * In QUnit the wait is replaced with {@link QUNIT_WAIT_MS}; in Rails system
 * specs it is capped at {@link RAILS_TESTING_WAIT_MS} without lengthening
 * shorter waits. A delayed callback still runs in a later turn in both suites.
 *
 * Accepts all of `debounce`'s call forms, including the optional trailing
 * `immediate` flag, and returns a timer that can be handed to `cancel`.
 */
function discourseDebounce(...args: unknown[]): Timer {
  // Ember's overloads describe individual call forms, not a spread of unknowns.
  const relay = debounce as (...args: unknown[]) => Timer;

  const isQUnit = DEBUG && isTesting();
  if (
    (isQUnit && useRealDelaysInTests) ||
    (!isQUnit && !(DEBUG && isRailsTesting()))
  ) {
    return relay(...args);
  }

  // Ember treats an explicitly undefined immediate flag as false.
  const lastArgument = args.at(-1);
  const waitIndex =
    typeof lastArgument === "boolean" || lastArgument === undefined
      ? args.length - 2
      : args.length - 1;

  if (isQUnit) {
    args[waitIndex] = QUNIT_WAIT_MS;
  } else {
    const originalWait = args[waitIndex];
    if (typeof originalWait === "number" || typeof originalWait === "string") {
      // Ember also accepts numeric strings and parses waits as integers.
      const wait = Number.parseInt(String(originalWait), 10);
      if (wait > RAILS_TESTING_WAIT_MS) {
        args[waitIndex] = RAILS_TESTING_WAIT_MS;
      }
    }
  }

  return relay(...args);
}

export default discourseDebounce as typeof debounce;
