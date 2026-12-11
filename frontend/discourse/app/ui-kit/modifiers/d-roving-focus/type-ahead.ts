import loadAccessibleName from "discourse/lib/load-accessible-name";

/**
 * Base sensitivity folds case AND diacritics, so `e` reaches a name starting with `É`. Case
 * folding alone would leave a reader unable to type an accented label on an unaccented keyboard.
 */
const COLLATOR = new Intl.Collator(undefined, {
  sensitivity: "base",
  usage: "search",
});

/** How long a buffered query survives without a keystroke before the next one starts afresh. */
const LAPSE_MS = 1000;

/** Operations and state needed to resolve a type-ahead keypress. */
export interface TypeAheadContext {
  editableController: boolean;
  logicalCount: number | undefined;

  /** Returns the number of selector-matched items currently mounted. */
  mountedCount: () => number;
  items: () => HTMLElement[];
  currentIndex: (items: HTMLElement[]) => number;
  activate: (item: HTMLElement) => void;
  reannounce: () => void;
  warnWindowed?: () => void;
}

/** Whether a keydown types a character rather than a shortcut. */
export function isTypeAheadKey(event: KeyboardEvent): boolean {
  // AltGr sets both Ctrl and Alt on ISO layouts, so only Ctrl without Alt is a shortcut.
  return (
    event.key.length === 1 &&
    !event.metaKey &&
    !(event.ctrlKey && !event.altKey)
  );
}

/** Matches buffered printable input against item accessible names. */
export default class TypeAhead {
  #query = "";
  #queryAt = 0;
  #accessibleName: ((element: Element) => string) | null = null;

  /** Characters typed before the names loaded, matched once they have. */
  #pending: { key: string; at: number; context: TypeAheadContext }[] = [];
  #namerPending = false;
  #destroyed = false;
  #enabled = false;
  #loader: typeof loadAccessibleName;

  /** @param loader - Loads the accessible-name implementation. */
  constructor(loader: typeof loadAccessibleName = loadAccessibleName) {
    this.#loader = loader;
  }

  /** Enables or disables matching and primes the accessible-name implementation. */
  configure(enabled: boolean): void {
    this.#enabled = enabled;
    this.#load();
  }

  /** Handles a claimed character and reports whether keyboard routing should stop. */
  handle(event: KeyboardEvent, context: TypeAheadContext): boolean {
    this.#expire(event.timeStamp);
    if (!this.#claims(event, context)) {
      return false;
    }
    // A claimed letter is consumed even without a match, so it can't also fire a page shortcut.
    event.preventDefault();
    this.#type(event.key, event.timeStamp, context);
    return true;
  }

  /** Types a character that reached the group some other way than a keydown on it. */
  type(key: string, context: TypeAheadContext): void {
    const now = performance.now();
    this.#expire(now);
    this.#type(key, now, context);
  }

  /** Prevents a pending name-loader result from reviving matching after teardown. */
  destroy(): void {
    this.#destroyed = true;
    this.#pending = [];
  }

  /** Adds a character to the query and moves to the match, if there is one. */
  #type(key: string, at: number, context: TypeAheadContext): void {
    if (!this.#accessibleName) {
      this.#pending.push({ key, at, context });
      // A group that never reconfigures would otherwise stay dead after a failed load, so the
      // keystroke itself is the retry.
      this.#load();
      return;
    }
    const items = context.items();
    // A partial window makes prefix search report a nearer mounted match while a truer one is
    // unmounted; compare against all mounted matches, not only the navigable subset.
    if (
      context.logicalCount != null &&
      context.logicalCount > context.mountedCount()
    ) {
      context.warnWindowed?.();
      return;
    }
    const repeated =
      this.#query !== "" && [...this.#query].every((char) => char === key);
    this.#query += key;
    this.#queryAt = at;
    if (!items.length) {
      return;
    }
    const from = context.currentIndex(items);
    const search = repeated ? key : this.#query;
    const match = this.#find(items, search, from, search.length > 1 ? 0 : 1);
    if (!match) {
      return;
    }
    if (from >= 0 && items[from] === match) {
      context.reannounce();
    } else {
      context.activate(match);
    }
  }

  #load(): void {
    if (!this.#enabled || this.#accessibleName || this.#namerPending) {
      return;
    }
    this.#namerPending = true;
    this.#loader().then(
      (namer) => {
        this.#namerPending = false;
        if (!this.#destroyed && this.#enabled) {
          this.#accessibleName = namer;
          const pending = this.#pending;
          this.#pending = [];
          for (const { key, at, context } of pending) {
            this.#expire(at);
            this.#type(key, at, context);
          }
        }
      },
      () => {
        this.#namerPending = false;
        this.#pending = [];
      }
    );
  }

  #expire(now: number): void {
    if (this.#query && now - this.#queryAt > LAPSE_MS) {
      this.#query = "";
    }
  }

  #claims(event: KeyboardEvent, context: TypeAheadContext): boolean {
    if (!isTypeAheadKey(event) || context.editableController) {
      return false;
    }
    // Space activates on an empty query and extends a non-empty one.
    return event.key !== " " || this.#query !== "";
  }

  /**
   * Finds the first prefix match at or after `from + offset`, wrapping once.
   *
   * @param items - The navigable items, in DOM order.
   * @param query - The buffer, or only the repeated character when cycling by initial.
   * @param from - The cursor position, or a negative value when there is no cursor.
   * @param offset - Whether to skip the item at the cursor.
   */
  #find(
    items: HTMLElement[],
    query: string,
    from: number,
    offset: number
  ): HTMLElement | undefined {
    const start = from < 0 ? 0 : (from + offset) % items.length;
    for (let step = 0; step < items.length; step++) {
      const candidate = items[(start + step) % items.length];
      const name = this.#accessibleName?.(candidate) ?? "";
      if (
        name.length >= query.length &&
        COLLATOR.compare(name.slice(0, query.length), query) === 0
      ) {
        return candidate;
      }
    }
    return undefined;
  }
}
