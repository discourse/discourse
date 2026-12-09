import { trackedObject } from "@ember/reactive/collections";
import { withPluginApi } from "discourse/lib/plugin-api";
import { mergeArgs } from "discourse/tests/helpers/ui-kit/select/select-engine-args";
import SelectEngine from "discourse/ui-kit/select/select-engine";

/**
 * Registers one `select-customizations` transformer for the rest of the test. The callback
 * receives the customizations registry, so a test writes only its own setup:
 * `customizeSelects((selects) => selects.forAll((spec) => spec.texts({ … })))`.
 *
 * @param {(selects: object) => unknown} register - Receives the registry and adds setups to it.
 */
export function customizeSelects(register) {
  withPluginApi((api) =>
    api.registerValueTransformer("select-customizations", ({ value }) => {
      register(value);
      return value;
    })
  );
}

/**
 * Builds an engine whose value is owned by the test, the way a parent owns `@value` and
 * updates it in `@onChange`. The value is tracked, so the engine reads it like a component
 * argument.
 *
 * @param {object} [opts] - Engine arguments; `value` is the starting value. `locked` and
 *   `requestClose` are passed as host callbacks, and `afterChange` runs after each change.
 * @returns {{ engine: SelectEngine, changes: Array<[unknown, unknown, object]>, setValue: (value: unknown) => void }}
 *   Each entry of `changes` is the emitted value, the selected options and the change details.
 *   `setValue` writes the value without going through the engine.
 */
export function controlledEngine(opts = {}) {
  const state = trackedObject({
    value: opts.value ?? (opts.multiple ? [] : null),
  });
  const changes = [];
  const engine = new SelectEngine(
    mergeArgs(opts, {
      get value() {
        return state.value;
      },
    }),
    {
      locked: opts.locked,
      requestClose: opts.requestClose,
      onChange: (nextValue, selected, change) => {
        state.value = nextValue;
        changes.push([nextValue, selected, change]);
        opts.afterChange?.(nextValue);
      },
    }
  );
  return { engine, changes, setValue: (next) => (state.value = next) };
}

/**
 * Holds every select's change continuations until the test calls them.
 *
 * @returns {Array<Function>} The queued continuations, in the order the changes were made.
 */
export function holdChanges() {
  const queued = [];
  customizeSelects((selects) =>
    selects.forAll((spec) => spec.change((next) => queued.push(next)))
  );
  return queued;
}
