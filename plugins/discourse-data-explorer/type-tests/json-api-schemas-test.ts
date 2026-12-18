import { filterEmpty, query } from "discourse/data/builders/json-api";
import type WarpStore from "discourse/services/warp-store";
import type { QueryRecord } from "../assets/javascripts/discourse/data/schemas/json-api/index.ts";

declare const store: WarpStore;
declare const queryRecord: QueryRecord;

async function verifyRequest() {
  const { content } = await store.request(
    query<QueryRecord>("queries", filterEmpty({ include: ["user", "groups"] }))
  );
  const first = content.data[0];
  first.user?.username satisfies string | undefined;
  first.groups[0].name satisfies string;

  // @ts-expect-error - a requested record is typed, not `any`
  void first.nope;
  // @ts-expect-error - a core belongsTo record is typed, not `any`
  void first.user?.nope;
  // @ts-expect-error - a core hasMany record is typed, not `any`
  void first.groups[0].nope;
}
void verifyRequest;

// @ts-expect-error - filterEmpty resolves through @warp-drive/utilities, not `any`
filterEmpty();

void store.cache.peek;
// @ts-expect-error - store.cache resolves through @warp-drive/json-api, not `any`
void store.cache.nope;

void queryRecord.hasMany("groups").links();
// @ts-expect-error - LegacyMode methods reject unknown relationships
queryRecord.hasMany("nope");
