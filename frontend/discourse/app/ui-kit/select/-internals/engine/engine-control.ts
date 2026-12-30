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

  /** The held value. */
  get value(): SelectValue {
    return this.#engine.value;
  }

  /** The current filter text. Empty for content that runs at rest. */
  get filter(): string {
    return this.#atRest ? "" : this.#engine.filter;
  }

  /** Whether asynchronous update work is in flight. */
  get pending(): boolean {
    return this.#engine.pending;
  }

  /**
   * Clears a nonempty selection, as a programmatic change. Does nothing once the select is being
   * destroyed.
   */
  clear(): void {
    if (!isDestroying(this.#engine)) {
      this.#engine.clear({ programmatic: true });
    }
  }

  /** Closes the overlay. Does nothing once the select is being destroyed. */
  close(): void {
    if (!isDestroying(this.#engine)) {
      this.#engine.requestClose();
    }
  }

  /**
   * Removes a held record, as a programmatic change. Does nothing once the select is being
   * destroyed.
   *
   * @param entry - The record or option to remove.
   */
  deselect(entry: SelectOptionLike): void {
    if (!isDestroying(this.#engine)) {
      this.#engine.deselect(entry, { programmatic: true });
    }
  }

  /**
   * Starts a new query. Does nothing once the select is being destroyed.
   *
   * @param request - What the reload keeps or resets.
   */
  reload(request?: SelectReloadRequest): void {
    if (!isDestroying(this.#engine)) {
      this.#engine.reload(request);
    }
  }

  /**
   * Selects a record, as a programmatic change. Does nothing once the select is being destroyed.
   *
   * @param entry - The record, or an option whose settings apply.
   */
  select(entry: SelectOptionLike): void {
    if (!isDestroying(this.#engine)) {
      this.#engine.select(entry, { programmatic: true });
    }
  }

  /**
   * Adds several entries in one programmatic change. Does nothing once the select is being
   * destroyed.
   *
   * @param entries - The records or options to add.
   */
  selectMany(entries: readonly SelectOptionLike[]): void {
    if (!isDestroying(this.#engine)) {
      this.#engine.selectMany(entries, { programmatic: true });
    }
  }

  /**
   * Runs event-time work with write authority until it ends or is superseded.
   *
   * @param work - The work, given its update scope.
   * @returns A promise that settles when the work ends.
   */
  update(
    work: (scope: SelectUpdateScope) => void | Promise<void>
  ): Promise<void> {
    return this.#engine.update(work);
  }
}
