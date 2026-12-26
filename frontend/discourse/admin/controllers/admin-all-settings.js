import { tracked } from "@glimmer/tracking";
import Controller from "@ember/controller";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { tabFilter } from "discourse/admin/lib/admin-ia-all-settings";
import { featureBreadcrumbs } from "discourse/admin/lib/admin-ia-breadcrumbs";

export default class AdminAllSettingsController extends Controller {
  @service currentUser;

  @tracked filter = null;
  @tracked tab = null;

  queryParams = ["filter", "tab"];

  // Filtered to a tab, the page sits under that feature.
  get featureBreadcrumbs() {
    const found = tabFilter(this.tab);
    return found
      ? featureBreadcrumbs(found.section, found.item, this.currentUser)
      : [];
  }

  // The text filter follows the page's search box, so the URL shares it.
  @action
  updateFilter(filter) {
    if ((this.filter ?? "") !== filter) {
      this.filter = filter || null;
    }
  }
}
