// Used for Category.asyncFindByIds
//
// It's a cache that handles multiple lookups at a time.
import { uniqueItemsFromArray } from "discourse/lib/array-tools";

/**
 * Fetches the values for many keys at once.
 *
 * @param keys - The keys the cache has no value for yet.
 * @returns The value for each key the source knows. A key it leaves out has no value.
 */
export type MultiCacheFetcher<K, V> = (keys: K[]) => Promise<Map<K, V>>;

export class MultiCache<K, V> {
  declare cb: MultiCacheFetcher<K, V>;
  declare values: Map<K, Promise<Map<K, V>>>;
  declare fetchTimes: (Date | undefined)[];

  constructor(cb: MultiCacheFetcher<K, V>) {
    this.cb = cb;
    this.values = new Map();
    this.fetchTimes = [];
  }

  reset() {
    this.values = new Map();
    this.fetchTimes = [];
  }

  /**
   * Tells whether the last two requests went out within a second of each other.
   *
   * @returns A truthy value when they did.
   */
  hadTooManyCalls() {
    const [t1, t2] = this.fetchTimes;
    // TODO(typescript-pending): TypeScript rejects subtracting dates, which
    // JavaScript does through their numeric values.
    return (
      t1 && t2 && (t2 as unknown as number) - (t1 as unknown as number) < 1000
    );
  }

  /**
   * Looks up many keys, requesting only the ones it has not requested before.
   *
   * @param ids - The keys to look up.
   * @returns The value for each key, or `undefined` for a key the source left out.
   */
  async fetch(ids: K[]): Promise<Map<K, V | undefined>> {
    const notFound: K[] = [];
    // TODO(typescript-pending): `uniqueItemsFromArray` is untyped and returns
    // `any[]`; it returns an array of the same items.
    ids = uniqueItemsFromArray(ids) as K[];

    for (const id of ids) {
      if (!this.values.has(id)) {
        notFound.push(id);
      }
    }

    if (notFound.length !== 0) {
      this.fetchTimes = [this.fetchTimes.at(-1), new Date()];
      const request = this.cb(notFound);

      for (const id of notFound) {
        this.values.set(id, request);
      }

      request.catch(() => {
        for (const id of notFound) {
          this.values.delete(id);
        }
      });
    }

    const response = new Map<K, V | undefined>();

    for (const id of ids) {
      // Every key was set above, either now or by an earlier call.
      response.set(id, (await this.values.get(id)!).get(id));
    }

    return response;
  }
}
