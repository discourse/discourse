import { trackedArray } from "@ember/reactive/collections";
import Theme from "discourse/admin/models/theme";
import { ajax } from "discourse/lib/ajax";

/**
 * Loads the themes for today's themes page and the Themes feature tab.
 *
 * @returns {Promise<any>} the themes, as a tracked array of Theme records
 */
export async function loadConfigThemes() {
  const data = await ajax("/admin/config/customize/themes");
  return trackedArray(
    data.themes.map((theme) =>
      // TODO(osama) MEGA HACK. remove the __type and __state properties when
      // we have rebuilt the theme "show" page and stopped requiring all
      // themes/components be loaded for the page.
      // If we use the store to load the themes here, the logic in afterFindAll
      // interfers with the themes objects already loaded for the theme "show"
      // page and breaks it.
      // If we don't use the store (and remove the __type and __state props
      // here), then the save method on the theme model breaks because it
      // expects the theme to be a store object.
      Theme.create({ ...theme, __type: "theme", __state: "created" })
    )
  );
}
