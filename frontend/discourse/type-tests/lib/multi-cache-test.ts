import { expectTypeOf } from "expect-type";
import { MultiCache } from "discourse/lib/multi-cache";

interface Gadget {
  id: number;
  name: string;
}

// The key and value types come from the fetcher.
const cache = new MultiCache(async (ids: number[]) => {
  return new Map(ids.map((id): [number, Gadget] => [id, { id, name: "" }]));
});

expectTypeOf(cache).toEqualTypeOf<MultiCache<number, Gadget>>();

// A key the fetcher leaves out has no value.
expectTypeOf(cache.fetch([1])).resolves.toEqualTypeOf<
  Map<number, Gadget | undefined>
>();

// Keys must match the fetcher's.
// @ts-expect-error a string key is not a number
void cache.fetch(["1"]);
