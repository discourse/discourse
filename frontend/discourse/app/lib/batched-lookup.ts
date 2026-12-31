import { schedule } from "@ember/runloop";
import { uniqueItemsFromArray } from "discourse/lib/array-tools";

/**
 * Fetches the values for many keys at once.
 *
 * @param keys - The keys to fetch.
 * @returns The value for each key the source knows. A key it leaves out has no value.
 */
export type BatchedLookupFetcher<K, V> = (keys: K[]) => Promise<Map<K, V>>;

interface Batch<K, V> {
  keys: K[];
  promise: Promise<Map<K, V>>;
  resolve: (answer: Map<K, V>) => void;
  reject: (reason: unknown) => void;
}

/**
 * Looks up many keys with as few requests as it can, and keeps nothing once a
 * request has answered.
 *
 * Keys asked for during one Ember run loop go out together in one batch, when
 * the run loop ends. A key already queued or waiting for an answer joins that
 * request instead of starting another. When a request settles, its keys are
 * forgotten, so the next lookup asks again; keep the answers wherever the
 * fetcher puts them.
 */
export class BatchedLookup<K, V> {
  #fetchMany: BatchedLookupFetcher<K, V>;
  #pending = new Map<K, Promise<Map<K, V>>>();
  #open: Batch<K, V> | null = null;
  #sendTimes: (Date | undefined)[] = [];

  /**
   * @param fetchMany - Fetches the values for one batch's keys.
   */
  constructor(fetchMany: BatchedLookupFetcher<K, V>) {
    this.#fetchMany = fetchMany;
  }

  /**
   * Forgets every queued and pending key. A batch that hasn't gone out yet is
   * never sent, and its lookups never settle.
   */
  reset() {
    this.#pending = new Map();
    this.#open = null;
    this.#sendTimes = [];
  }

  /**
   * Tells whether the last two batches went out within a second of each other.
   *
   * @returns True when they did.
   */
  hadTooManyCalls() {
    const [t1, t2] = this.#sendTimes;
    return Boolean(t1 && t2 && t2.getTime() - t1.getTime() < 1000);
  }

  /**
   * Looks up many keys. Keys not already queued or waiting for an answer join
   * the batch that goes out when the current run loop ends.
   *
   * @param keys - The keys to look up.
   * @returns The value for each key, or `undefined` for a key the source left out.
   */
  async fetch(keys: K[]): Promise<Map<K, V | undefined>> {
    // TODO(typescript-pending): `uniqueItemsFromArray` is untyped and returns
    // `any[]`; it returns an array of the same items.
    const unique = uniqueItemsFromArray(keys) as K[];

    // Each key's request is read now: by the time an earlier one settles, a
    // later key may already have been forgotten.
    const requests = unique.map((key) => {
      let request = this.#pending.get(key);
      if (!request) {
        request = this.#queue(key);
      }
      return request;
    });

    const answers = await Promise.all(requests);
    return new Map(unique.map((key, index) => [key, answers[index].get(key)]));
  }

  #queue(key: K): Promise<Map<K, V>> {
    if (!this.#open) {
      let resolve!: Batch<K, V>["resolve"];
      let reject!: Batch<K, V>["reject"];
      const promise = new Promise<Map<K, V>>((done, fail) => {
        resolve = done;
        reject = fail;
      });
      const batch = { keys: [], promise, resolve, reject };
      this.#open = batch;
      schedule("actions", () => this.#send(batch));
    }

    this.#open.keys.push(key);
    this.#pending.set(key, this.#open.promise);
    return this.#open.promise;
  }

  #send(batch: Batch<K, V>) {
    // `reset()` dropped this batch before it went out.
    if (batch !== this.#open) {
      return;
    }
    this.#open = null;
    this.#sendTimes = [this.#sendTimes.at(-1), new Date()];

    this.#fetchMany(batch.keys).then(batch.resolve, batch.reject);

    const forget = () => {
      for (const key of batch.keys) {
        // After a reset, the key may belong to a newer request.
        if (this.#pending.get(key) === batch.promise) {
          this.#pending.delete(key);
        }
      }
    };
    batch.promise.then(forget, forget);
  }
}
