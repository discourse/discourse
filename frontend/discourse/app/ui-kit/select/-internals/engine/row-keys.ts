import { assert } from "@ember/debug";

/**
 * Starts every key the engine builds for a row with no value key of its own. A record key that
 * starts with it is escaped, so the two never collide.
 */
export const ENGINE_KEY_PREFIX = "__ds:";

/** Prefixes a row key with the reserved namespace. */
export function engineKey(tag: string): string {
  return `${ENGINE_KEY_PREFIX}${tag}`;
}

/** A record's key, escaped when it would read as an engine key. */
export function recordKey(key: string): string {
  return key.startsWith(ENGINE_KEY_PREFIX) ? engineKey(key) : key;
}

/**
 * The identity of a group key, shared by grouping and the keys of group rows. Keys that print
 * the same form one group; an unset key is tagged apart so it never joins the string
 * `"undefined"`.
 */
export function groupIdentity(key: unknown): string {
  assert(
    "DSelect: a group key must be a primitive",
    key === null || (typeof key !== "object" && typeof key !== "function")
  );
  return key === undefined ? "u" : `s:${String(key)}`;
}
