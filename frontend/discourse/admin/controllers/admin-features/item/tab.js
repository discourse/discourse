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

  @tracked address = null;
  @tracked asc = null;
  @tracked created_by_id = null;
  @tracked created_from = null;
  @tracked created_through = null;
  @tracked email_type = null;
  @tracked end_date = null;
  @tracked error = null;
  @tracked field = null;
  @tracked filter = null;
  @tracked filters = null;
  @tracked from = null;
  @tracked last_seen_at = null;
  @tracked list = null;
  @tracked locale = null;
  @tracked onlySelectedLocale = null;
  @tracked order = null;
  @tracked outdated = null;
  @tracked overridden = null;
  @tracked q = null;
  @tracked range = null;
  @tracked reply_key = null;
  @tracked repoName = null;
  @tracked repoUrl = null;
  @tracked start_date = null;
  @tracked status = null;
  @tracked subject = null;
  @tracked theme_id = null;
  @tracked to = null;
  @tracked type = null;
  @tracked untranslated = null;
  @tracked user = null;
  @tracked username = null;
  @tracked uses_default = null;

  queryParams = [
    "address",
    "asc",
    "created_by_id",
    "created_from",
    "created_through",
    "email_type",
    "end_date",
    "error",
    "field",
    "filter",
    "filters",
    "from",
    "last_seen_at",
    "list",
    "locale",
    "onlySelectedLocale",
    "order",
    "outdated",
    "overridden",
    "q",
    "range",
    "reply_key",
    "repoName",
    "repoUrl",
    "start_date",
    "status",
    "subject",
    "theme_id",
    "to",
    "type",
    "untranslated",
    "user",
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
