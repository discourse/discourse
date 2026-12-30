import { trackedObject } from "@ember/reactive/collections";
import { waitForPromise } from "@ember/test-waiters";
import { modifier } from "ember-modifier";

/** One item to render: a present one, or one kept on screen while it exits. */
export interface PresenceEntry<T extends { key: unknown }> {
  /** The item. */
  item: T;
  /** The item's key, unique among the entries. */
  key: unknown;
  /** The item's position among the present items, or -1 while it exits. */
  index: number;
  /** Whether the item is on its way out. */
  exiting: boolean;
  /** Drops an exiting item once its exit has ended. */
  done?: () => void;
}

/**
 * Keeps an item rendered for its exit after it stops being held, so the stylesheet can animate
 * it out. `withExits` gives the shown items plus any exiting ones, each in the place it last
 * had. An exiting item stays until `exited` reports its exit ended. One held again before that
 * is simply present, so an item that only moved, or comes back, never exits.
 *
 * Call `reset` when the list stops being shown, while its items load say. Items that go
 * meanwhile then never come back only to exit.
 */
export default class AnimatedPresence<T extends { key: unknown }> {
  /** Keys whose exit ended since the entries were last worked out. */
  #ended = new Set<unknown>();
  #previous: PresenceEntry<T>[] = [];

  /** Changes when an exit ends, so the entries are worked out again. */
  #version = trackedObject({ value: 0 });

  /**
   * Whether an item rendered last time is on its way out: no longer held, with its exit not yet
   * ended. Unlike `withExits` it changes nothing, so it can be read anywhere in a render.
   *
   * @param held - Every held item.
   * @returns Whether an item is exiting.
   */
  exiting(held: readonly T[]): boolean {
    // Read so that an exit ending answers again.
    void this.#version.value;
    const heldKeys = new Set(held.map((item) => item.key));
    return this.#previous.some(
      (entry) => !heldKeys.has(entry.key) && !this.#ended.has(entry.key)
    );
  }

  /** Forgets what was rendered, so nothing exits when the list is next shown. */
  reset(): void {
    this.#ended.clear();
    this.#previous = [];
  }

  /**
   * Works out what to render: the shown items, with exiting ones in their last places.
   *
   * @param shown - The items to show, in order.
   * @param held - Every held item, shown or not, so one only hidden by a limit doesn't exit.
   * @returns The entries to render, in order.
   */
  withExits(
    shown: readonly T[] = [],
    held: readonly T[] = shown
  ): PresenceEntry<T>[] {
    // Read so that an exit ending works the entries out again.
    void this.#version.value;
    const heldKeys = new Set(held.map((item) => item.key));
    const shownAt = new Map(shown.map((item, index) => [item.key, index]));

    // Walks the last render in order, so each exiting item goes back after the shown item it
    // last followed (-1 for none). An item still held but past a limit, or whose exit ended, is
    // left out.
    const exitsAfter = new Map<number, PresenceEntry<T>[]>();
    let after = -1;
    for (const previous of this.#previous) {
      const at = shownAt.get(previous.key);
      if (at !== undefined) {
        after = at;
      } else if (
        !heldKeys.has(previous.key) &&
        !this.#ended.has(previous.key)
      ) {
        const exits = exitsAfter.get(after) ?? [];
        exits.push(previous.exiting ? previous : this.#exit(previous));
        exitsAfter.set(after, exits);
      }
    }

    const entries: PresenceEntry<T>[] = [...(exitsAfter.get(-1) ?? [])];
    shown.forEach((item, index) => {
      entries.push(
        { item, key: item.key, index, exiting: false },
        ...(exitsAfter.get(index) ?? [])
      );
    });
    this.#ended.clear();
    this.#previous = entries;
    return entries;
  }

  #exit(entry: PresenceEntry<T>): PresenceEntry<T> {
    return {
      item: entry.item,
      key: entry.key,
      index: -1,
      exiting: true,
      done: () => {
        this.#ended.add(entry.key);
        this.#version.value++;
      },
    };
  }
}

/**
 * Calls `done` once the element's animations have finished, for an exiting entry. With no
 * animation, because motion is off or reduced, that is straight after the render.
 */
export const exited = modifier(
  (element: HTMLElement, [done]: [done: (() => void) | undefined]) => {
    if (!done) {
      return;
    }
    let cancelled = false;
    const animations = element.getAnimations();
    const finished = Promise.allSettled(
      animations.map((animation) => animation.finished)
    ).then(() => {
      if (!cancelled) {
        done();
      }
    });
    // An exit that doesn't animate still owes a render; one that does is the test's to end.
    if (!animations.length) {
      void waitForPromise(finished);
    }
    return () => {
      cancelled = true;
    };
  }
);
