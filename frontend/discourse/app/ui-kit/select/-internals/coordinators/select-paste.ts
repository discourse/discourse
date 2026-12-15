import type { SelectHostArgs } from "discourse/ui-kit/select/-internals/coordinators/select-host";
import { isThenable } from "discourse/ui-kit/select/-internals/engine/extensions";
import type {
  default as SelectEngine,
  SelectOptionLike,
} from "discourse/ui-kit/select/select-engine";

/**
 * Adds a parsed paste to a multi-select as an ordinary update. Its answer is dropped when the load
 * context changed meanwhile, since the names were read under other rules.
 *
 * @param event - The paste event.
 * @param deps - The engine, the parser, the lock, and the host's search and count cleanup.
 * @returns The update's promise, or nothing when the browser keeps the paste.
 */
export function handlePaste(
  event: ClipboardEvent,
  deps: {
    engine: SelectEngine;
    parsePaste?: SelectHostArgs["parsePaste"];
    locked: boolean;
    clearQuery: () => void;
    suppressCount: () => void;
  }
): void | Promise<void> {
  const { engine } = deps;
  if (!engine.multiple || deps.locked) {
    return;
  }
  const edits = engine.searchEdits;
  const contextUnchanged = engine.captureLoadContext();
  const result = (deps.parsePaste ?? engine.parsePaste)(
    event.clipboardData?.getData("text/plain") ?? "",
    { filter: engine.filter, config: engine.config, value: engine.value }
  );
  if (result == null) {
    return;
  }
  event.preventDefault();
  return engine.update((scope) => {
    const add = (entries: readonly SelectOptionLike[] | null | undefined) => {
      if (!entries?.length || !scope.current || !contextUnchanged()) {
        return;
      }
      scope.selectMany(entries);
      // Change middleware may have superseded the paste with a write of its own.
      if (scope.current && engine.searchEdits === edits) {
        deps.suppressCount();
        deps.clearQuery();
      }
    };
    if (isThenable(result)) {
      // A rejected parse adds nothing, like a parse that found nothing.
      return Promise.resolve(result).then(add, () => {});
    }
    add(result);
  });
}
