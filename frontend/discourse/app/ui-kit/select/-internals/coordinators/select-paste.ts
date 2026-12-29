import { isDestroying } from "@ember/destroyable";
import type { SelectHostArgs } from "discourse/ui-kit/select/-internals/coordinators/select-host";
import { isThenable } from "discourse/ui-kit/select/-internals/engine/extensions";
import type {
  default as SelectEngine,
  SelectOptionLike,
} from "discourse/ui-kit/select/select-engine";

/**
 * Adds a paste into an empty multi-select search as an ordinary update, which a search edit
 * cancels. A search with text takes the paste as typed text. The answer is dropped when the load
 * context changed meanwhile, since the names were read under other rules.
 *
 * @param event - The paste event.
 * @param deps - The engine, the parser, the lock, and the host's announcer.
 * @returns The update's promise, or nothing when the browser keeps the paste.
 */
export function handlePaste(
  event: ClipboardEvent,
  deps: {
    engine: SelectEngine;
    parsePaste?: SelectHostArgs["parsePaste"];
    locked: boolean;
    announce: (message: string) => void;
  }
): void | Promise<void> {
  const { engine } = deps;
  if (!engine.multiple || deps.locked || engine.filter !== "") {
    return;
  }
  const contextUnchanged = engine.captureLoadContext();
  const result = (deps.parsePaste ?? engine.parsePaste)(
    event.clipboardData?.getData("text/plain") ?? "",
    { config: engine.config, value: engine.value }
  );
  if (result == null) {
    return;
  }
  event.preventDefault();
  return engine.update((scope) => {
    const add = (entries: readonly SelectOptionLike[] | null | undefined) => {
      if (!entries || !scope.current || !contextUnchanged()) {
        return;
      }
      scope.selectMany(entries);
    };
    if (isThenable(result)) {
      // Only a paste still waiting for its parser is cancelled; the select going away isn't news.
      const cancelled = () => {
        if (!isDestroying(engine)) {
          deps.announce(engine.text("pasteCancelled"));
        }
      };
      scope.signal.addEventListener("abort", cancelled);
      const answered = () =>
        scope.signal.removeEventListener("abort", cancelled);
      // A rejected parse adds nothing, like a parse that found nothing.
      return Promise.resolve(result).then((entries) => {
        answered();
        add(entries);
      }, answered);
    }
    add(result);
  });
}
