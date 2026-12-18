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

  @tracked asc = null;
  @tracked created_by_id = null;
  @tracked created_from = null;
  @tracked created_through = null;
  @tracked email_type = null;
  @tracked end_date = null;
  @tracked field = null;
  @tracked filter = null;
  @tracked filters = null;
  @tracked last_seen_at = null;
  @tracked list = null;
  @tracked locale = null;
  @tracked onlySelectedLocale = null;
  @tracked order = null;
  @tracked outdated = null;
  @tracked overridden = null;
  @tracked q = null;
  @tracked range = null;
  @tracked start_date = null;
  @tracked theme_id = null;
  @tracked type = null;
  @tracked untranslated = null;
  @tracked username = null;
  @tracked uses_default = null;

  queryParams = [
    "asc",
    "created_by_id",
    "created_from",
    "created_through",
    "email_type",
    "end_date",
    "field",
    "filter",
    "filters",
    "last_seen_at",
    "list",
    "locale",
    "onlySelectedLocale",
    "order",
    "outdated",
    "overridden",
    "q",
    "range",
    "start_date",
    "theme_id",
    "type",
    "untranslated",
    "username",
    "uses_default",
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
