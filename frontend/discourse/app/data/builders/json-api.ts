import type { ReactiveDataDocument } from "@warp-drive/core/reactive";
import type { QueryParamsSource } from "@warp-drive/core/types/params";
import type {
  TypedRecordInstance,
  TypeFromInstance,
} from "@warp-drive/core/types/record";
import type {
  ConstrainedRequestOptions,
  QueryRequestOptions,
} from "@warp-drive/core/types/request";
import { filterEmpty } from "@warp-drive/utilities";
import { query as warpQuery } from "@warp-drive/utilities/json-api";

// Exposed here because plugins and themes can't import npm modules directly.
export { filterEmpty };

/**
 * Builds a JSON:API collection request with bracket-style list parameters
 * (`include[]=…`). Use this untyped form for sparse `fields[…]` requests.
 */
export function query(
  type: string,
  params?: QueryParamsSource,
  options?: ConstrainedRequestOptions
): QueryRequestOptions;

/** Types the response as full `T` records. Do not use with sparse `fields[…]`. */
export function query<T extends TypedRecordInstance>(
  type: TypeFromInstance<T>,
  params?: QueryParamsSource,
  options?: ConstrainedRequestOptions
): QueryRequestOptions<ReactiveDataDocument<T[]>>;

export function query(
  type: string,
  params?: QueryParamsSource,
  options: ConstrainedRequestOptions = {}
): QueryRequestOptions {
  return warpQuery(type, params, {
    urlParamsSettings: { arrayFormat: "bracket" },
    ...options,
  });
}
