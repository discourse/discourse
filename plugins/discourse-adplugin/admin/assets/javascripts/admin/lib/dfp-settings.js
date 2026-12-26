import { trackedArray } from "@ember/reactive/collections";
import { ajax } from "discourse/lib/ajax";
import Category from "discourse/models/category";

// The panel also renders outside the plugin's routes, so its links name it.
export const PLUGIN_ID = "discourse-adplugin";

export const DFP_CATEGORY_SETTINGS_PATH =
  "/admin/plugins/pluginad/dfp_category_settings";

export async function loadDfpCategorySettings() {
  const data = await ajax(DFP_CATEGORY_SETTINGS_PATH);

  return trackedArray(
    data.dfp_category_settings.map((setting) => ({
      ...setting,
      category: Category.findById(setting.category_id),
    }))
  );
}
