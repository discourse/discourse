/**
 * Joins description ids into an `aria-describedby` value, dropping the empty ones.
 *
 * @param ids - The component's own description ids and the consumer's `@describedBy`.
 * @returns The space-separated ids, or `undefined` when none remain.
 */
export default function describedBy(
  ...ids: Array<string | undefined | false>
): string | undefined {
  const tokens = ids.filter(Boolean);
  return tokens.length ? tokens.join(" ") : undefined;
}
