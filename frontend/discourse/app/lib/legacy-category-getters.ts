import deprecated from "discourse/lib/deprecated";

const reported = new Set<string>();

/** Clears the getter notices' deduplication between tests. */
export function resetCategoryGetterNotices() {
  reported.clear();
}

/**
 * Reports a read of a user's or group's category getter, such as `watchedCategories`, while the
 * new select controls are on. Core reads these getters only from the legacy select-kit branches,
 * so a read then comes from a theme or plugin. Each getter is reported once.
 *
 * TODO (select-kit-replacement-cleanup): Delete this module with the getters.
 *
 * @param siteSettings - The site settings, holding `enable_new_select_controls`.
 * @param getter - The getter that was read, such as `User#watchedCategories`.
 * @param field - The ids field to read instead, such as `watched_category_ids`.
 */
export default function deprecateCategoryGetter(
  siteSettings: { enable_new_select_controls?: unknown },
  getter: string,
  field: string
) {
  if (!siteSettings.enable_new_select_controls || reported.has(getter)) {
    return;
  }
  reported.add(getter);

  deprecated(
    `\`${getter}\` is deprecated while \`enable_new_select_controls\` is on. Read \`${field}\` instead, and look the categories up with \`Category.asyncFindByIds\`.`,
    {
      id: "discourse.legacy-select.category-getters",
      since: "2027.1.0",
      url: "https://meta.discourse.org/t/-/420984",
    }
  );
}
