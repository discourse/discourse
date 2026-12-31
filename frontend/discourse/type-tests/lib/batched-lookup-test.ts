import { expectTypeOf } from "expect-type";
import { BatchedLookup } from "discourse/lib/batched-lookup";
import { MultiCache } from "discourse/lib/multi-cache";

interface Gadget {
  id: number;
  name: string;
}

// The key and value types come from the fetcher.
const lookup = new BatchedLookup(async (ids: number[]) => {
  return new Map(ids.map((id): [number, Gadget] => [id, { id, name: "" }]));
});

expectTypeOf(lookup).toEqualTypeOf<BatchedLookup<number, Gadget>>();

// A key the fetcher leaves out has no value.
expectTypeOf(lookup.fetch([1])).resolves.toEqualTypeOf<
  Map<number, Gadget | undefined>
>();

// Keys must match the fetcher's.
// @ts-expect-error a string key is not a number
void lookup.fetch(["1"]);

// The old name is the same class.
expectTypeOf<MultiCache<number, Gadget>>().toEqualTypeOf<
  BatchedLookup<number, Gadget>
>();
