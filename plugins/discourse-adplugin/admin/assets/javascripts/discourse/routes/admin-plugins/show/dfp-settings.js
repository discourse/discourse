import DiscourseRoute from "discourse/routes/discourse";
import { loadDfpCategorySettings } from "../../../../admin/lib/dfp-settings.js";

export default class AdminPluginsShowDfpSettings extends DiscourseRoute {
  async model() {
    return { settings: await loadDfpCategorySettings() };
  }
}
