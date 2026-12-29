import { trackedObject } from "@ember/reactive/collections";
import { withPluginApi } from "discourse/lib/plugin-api";
import { mergeArgs } from "discourse/tests/helpers/ui-kit/select/select-engine-args";
import type { SelectExtensionRegistry } from "discourse/ui-kit/select/-internals/engine/extensions";
import SelectEngine, {
  type SelectChange,
  type SelectEngineHooks,
  type SelectEngineInit,
  type SelectValue,
} from "discourse/ui-kit/select/select-engine";

/** One recorded change: the emitted value, the selected records and the change details. */
type RecordedChange = Parameters<NonNullable<SelectEngineHooks["onChange"]>>;

/**
 * Registers one `d-select-extensions` transformer for the rest of the test. The callback
 * receives the extensions registry, so a test writes only its own setup:
 * `extendSelects((selects) => selects.forAll((spec) => spec.config(() => ({ texts: { … } }))))`.
 *
 * @param register - Receives the registry and adds setups to it.
 */
export function extendSelects(
  register: (selects: SelectExtensionRegistry) => unknown
): void {
  withPluginApi((api) =>
    api.registerValueTransformer(
      "d-select-extensions",
      ({ value }: { value: SelectExtensionRegistry }) => {
        register(value);
        return value;
      }
    )
  );
}

/**
 * Builds an engine whose value is owned by the test, the way a parent owns `@value` and
 * updates it in `@onChange`. The value is tracked, so the engine reads it like a component
 * argument.
 *
 * @param opts - Engine arguments; `value` is the starting value. `locked` and `requestClose`
 *   are passed as host callbacks, and `afterChange` runs after each change.
 * @returns The engine; `changes`, where each entry is the emitted value, the selected records
 *   and the change details; and `setValue`, which writes the value without going through the
 *   engine.
 */
export function controlledEngine(
  opts: SelectEngineInit & {
    locked?: SelectEngineHooks["locked"];
    requestClose?: SelectEngineHooks["requestClose"];
    afterChange?: (value: RecordedChange[0]) => void;
  } = {}
): {
  engine: SelectEngine;
  changes: RecordedChange[];
  setValue: (value: SelectValue) => void;
} {
  const state = trackedObject<{ value: SelectValue }>({
    value: opts.value ?? (opts.multiple ? [] : null),
  });
  const changes: RecordedChange[] = [];
  const engine = new SelectEngine(
    mergeArgs<SelectEngineInit>(opts, {
      get value() {
        return state.value;
      },
    }),
    {
      locked: opts.locked,
      requestClose: opts.requestClose,
      onChange: (
        nextValue: RecordedChange[0],
        selected: RecordedChange[1],
        change: SelectChange
      ) => {
        state.value = nextValue;
        changes.push([nextValue, selected, change]);
        opts.afterChange?.(nextValue);
      },
    }
  );
  return { engine, changes, setValue: (next) => (state.value = next) };
}
