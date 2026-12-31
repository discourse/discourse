import type Category from "discourse/models/category";
import type SiteSettingsService from "discourse/services/site-settings";
import type { SelectRecord } from "discourse/ui-kit/select/select-engine";

/** A category given by id, numeric string or record, as `@scope` and `@prioritize` take it. */
export type CategoryValue = Category | number | string;

/** TODO(typescript-pending): Remove once the settings factory declares runtime keys. */
export interface CategorySettings extends SiteSettingsService {
  allow_uncategorized_topics: boolean;
  fixed_category_positions: boolean;
  fixed_category_positions_on_create: boolean;
}

/** Select records keep the site's category without copying model getters onto them. */
export interface CategoryRecord extends SelectRecord {
  /** Numeric category key, or a distinct action/shortcut key. */
  id: number | string;
  /** Accessible row name, including translated action wording. */
  name: string;
  /** The site's category, absent for shortcut rows. */
  category?: Category;
  /** Set on a family's own category only, which groups it alone so its footer follows it. */
  familyKey?: number;
}
