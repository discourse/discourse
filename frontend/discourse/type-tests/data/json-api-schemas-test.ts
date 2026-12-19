import type { ReactiveDataDocument } from "@warp-drive/core/reactive";
import type { QueryRequestOptions } from "@warp-drive/core/types/request";
import { expectTypeOf } from "expect-type";
import { query } from "discourse/data/builders/json-api";
import type { GroupRecord } from "discourse/data/schemas/json-api/index";
import type WarpStore from "discourse/services/warp-store";

declare const store: WarpStore;

const groupsRequest = query<GroupRecord>("groups");
expectTypeOf(groupsRequest).toEqualTypeOf<
  QueryRequestOptions<ReactiveDataDocument<GroupRecord[]>>
>();
expectTypeOf(query("groups")).toEqualTypeOf<QueryRequestOptions>();
expectTypeOf(query<GroupRecord>)
  .parameter(0)
  .toEqualTypeOf<"groups">();

async function verifyRequest() {
  const { content } = await store.request(groupsRequest);
  expectTypeOf(content.data).toEqualTypeOf<GroupRecord[]>();
}
void verifyRequest;

expectTypeOf<GroupRecord>().pick<"id" | "name">().toEqualTypeOf<{
  readonly id: string;
  readonly name: string;
}>();
