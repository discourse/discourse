/**
 * Cleans a typed tag name the way the server's `DiscourseTagging.clean_tag` does, step for step,
 * so a created tag is stored as shown. `tests/fixtures/tag-clean-parity.json` pins both sides.
 *
 * @param input - The name as typed.
 * @param siteSettings - The settings `clean_tag` reads.
 * @returns The name the server would store.
 */
export function cleanTagName(
  input: string,
  siteSettings: {
    max_tag_length: number;
    force_lowercase_tags: boolean;
  }
): string {
  if (siteSettings.force_lowercase_tags) {
    input = input.toLowerCase();
  }
  const cleaned = input
    // Ruby's strip removes only ASCII whitespace and NUL; other spaces become dashes below.
    .replace(/^[\0\t\n\v\f\r ]+|[\0\t\n\v\f\r ]+$/g, "")
    .replace(/\p{White_Space}+/gu, "-")
    // Ruby's [[:word:][:punct:]], whose punctuation includes these ASCII symbols.
    .replace(/[^\p{L}\p{M}\p{Nd}\p{Pc}\p{P}$+<=>^`|~]+/gu, "")
    .replace(/[\/\?#\[\]@!\$&'\(\)\*\+,;=%\\`^\s|\{\}"<>]+/g, "")
    .replace(/-{2,}/g, "-");
  return Array.from(cleaned)
    .slice(0, siteSettings.max_tag_length)
    .join("")
    .replace(/^\.+|\.+$/g, "");
}

/**
 * Sorts usable tags before disabled ones, each group by name, or returns the rows untouched when
 * `alphabetical` is false. A row whose stored name (`original_name` when the name shown is
 * translated) equals `exact`, ignoring case, leads its group, as the server ranks it.
 *
 * @param rows - The tag search results.
 * @param options - `alphabetical` turns sorting on; `exact` is the cleaned search term.
 * @returns The sorted rows, or `rows` itself when not sorting.
 */
export function sortTagRows<
  T extends { name: string; original_name?: string; disabled?: boolean },
>(
  rows: T[],
  { alphabetical, exact }: { alphabetical: boolean; exact?: string }
): T[] {
  if (!alphabetical) {
    return rows;
  }
  const term = exact?.toLowerCase();
  const isExact = (row: T) =>
    !!term && (row.original_name ?? row.name).toLowerCase() === term;
  const byName = (a: T, b: T) =>
    Number(isExact(b)) - Number(isExact(a)) || a.name.localeCompare(b.name);
  return [
    ...rows.filter((row) => !row.disabled).sort(byName),
    ...rows.filter((row) => row.disabled).sort(byName),
  ];
}
