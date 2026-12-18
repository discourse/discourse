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

  @tracked end_date = null;
  @tracked field = null;
  @tracked filter = null;
  @tracked filters = null;
  @tracked list = null;
  @tracked locale = null;
  @tracked onlySelectedLocale = null;
  @tracked outdated = null;
  @tracked overridden = null;
  @tracked q = null;
  @tracked range = null;
  @tracked start_date = null;
  @tracked theme_id = null;
  @tracked type = null;
  @tracked untranslated = null;

  queryParams = [
    "end_date",
    "field",
    "filter",
    "filters",
    "list",
    "locale",
    "onlySelectedLocale",
    "outdated",
    "overridden",
    "q",
    "range",
    "start_date",
    "theme_id",
    "type",
    "untranslated",
  ];

  get tabQueryParams() {
    const params = { ...this.router.currentRoute?.queryParams };
    for (const name of this.queryParams) {
      params[name] = this[name];
    }
    return params;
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
