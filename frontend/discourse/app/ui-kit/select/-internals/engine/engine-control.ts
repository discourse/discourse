import { isDestroying } from "@ember/destroyable";
import type SelectEngine from "discourse/ui-kit/select/select-engine";
import type { SelectOptionLike } from "./select-option.ts";
import type {
  SelectControl,
  SelectReloadRequest,
  SelectUpdateScope,
  SelectValue,
} from "./types.ts";

/** The {@link SelectControl} an engine hands out, frozen and guarded against a destroyed select. */
export default class EngineControl implements SelectControl {
  #engine: SelectEngine;
  #atRest: boolean;

  /**
   * @param engine - The engine it controls.
   * @param atRest - Whether it reports an empty filter, for content that runs at rest.
   */
  constructor(engine: SelectEngine, atRest = false) {
    this.#engine = engine;
    this.#atRest = atRest;
    Object.freeze(this);
  }

  get value(): SelectValue {
    return this.#engine.value;
  }

  get filter(): string {
    return this.#atRest ? "" : this.#engine.filter;
  }

  get pending(): boolean {
    return this.#engine.pending;
  }

  clear(): void {
    if (!isDestroying(this.#engine)) {
      this.#engine.clear({ programmatic: true });
    }
  }

  close(): void {
    if (!isDestroying(this.#engine)) {
      this.#engine.requestClose();
    }
  }

  deselect(entry: SelectOptionLike): void {
    if (!isDestroying(this.#engine)) {
      this.#engine.deselect(entry, { programmatic: true });
    }
  }

  /** Starts a new query while the select is alive, preserving update authority. */
  reload(request?: SelectReloadRequest): void {
    if (!isDestroying(this.#engine)) {
      this.#engine.reload(request);
    }
  }

  select(entry: SelectOptionLike): void {
    if (!isDestroying(this.#engine)) {
      this.#engine.select(entry, { programmatic: true });
    }
  }

  /** Adds a batch while the select is alive. */
  selectMany(entries: readonly SelectOptionLike[]): void {
    if (!isDestroying(this.#engine)) {
      this.#engine.selectMany(entries, { programmatic: true });
    }
  }

  update(
    work: (scope: SelectUpdateScope) => void | Promise<void>
  ): Promise<void> {
    return this.#engine.update(work);
  }
}
