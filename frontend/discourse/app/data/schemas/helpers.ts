import type { TypedRecordInstance } from "@warp-drive/core/types/record";
import type {
  LegacyAttributeField,
  LegacyBelongsToField,
  LegacyHasManyField,
  LegacyResourceSchema,
} from "@warp-drive/core/types/schema/fields";
import type { Type } from "@warp-drive/core/types/symbols";
import type { HasMany } from "@warp-drive/legacy/model";
import {
  withDefaults,
  type WithLegacy,
} from "@warp-drive/legacy/model/migration-support";

// Schemas annotate their export as `LegacyResourceSchema` so the emitted
// `.d.ts` doesn't anchor through pnpm's `.pnpm/...` path (TS2883).
export { withDefaults, type HasMany, type LegacyResourceSchema, type Type };

/** A JSON value, including `null` and nested arrays or objects. */
export type JsonValue =
  | string
  | number
  | boolean
  | null
  | JsonValue[]
  | { [key: string]: JsonValue };

/** A persisted JSON:API record with LegacyMode methods and a string ID. */
export type JsonApiRecord<T extends TypedRecordInstance> = Omit<
  WithLegacy<T>,
  "id"
> & {
  readonly id: string;
};

export function attrs(...names: string[]): LegacyAttributeField[] {
  return names.map((name) => ({ kind: "attribute", name }));
}

export function belongsTo(name: string, type: string): LegacyBelongsToField {
  return {
    kind: "belongsTo",
    name,
    type,
    options: { async: false, inverse: null },
  };
}

export function hasMany(name: string, type: string): LegacyHasManyField {
  return { ...belongsTo(name, type), kind: "hasMany" };
}
