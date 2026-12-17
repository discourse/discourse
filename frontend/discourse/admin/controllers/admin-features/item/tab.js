import { tracked } from "@glimmer/tracking";
import Controller from "@ember/controller";
import { action } from "@ember/object";
import { service } from "@ember/service";

// Spike: query params of embedded tabs, so filtered views can be shared.
// Tabs report changes to the params declared here (`list` pushes, so Back
// moves between users lists). Today's lists that write their own filters
// and sorting to the URL (DFilterControls) get them handed back on load.
export default class AdminFeaturesItemTabController extends Controller {
  @service router;

  @tracked filter = null;
  @tracked filters = null;
  @tracked list = null;
  @tracked type = null;

  queryParams = ["filter", "filters", "list", "type"];

  get tabQueryParams() {
    const { filter, filters, list, type } = this;
    return {
      ...this.router.currentRoute?.queryParams,
      filter,
      filters,
      list,
      type,
    };
  }

  @action
  changeTabQueryParams(params) {
    for (const [name, value] of Object.entries(params)) {
      if (this.queryParams.includes(name)) {
        this[name] = value ?? null;
      }
    }
  }
}
