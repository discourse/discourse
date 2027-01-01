import { i18n } from "discourse-i18n";

/**
 * The "All" category type of the category management list: no type filter.
 *
 * @returns {object} A category type, shaped like the site's `category_types`.
 */
export function allCategoriesType() {
  return {
    id: "all",
    name: i18n("admin.config.category_management.types.all.title"),
    title: i18n("admin.config.category_management.types.all.title"),
    description: i18n("admin.config.category_management.types.all.description"),
    available: true,
    visible: true,
  };
}
