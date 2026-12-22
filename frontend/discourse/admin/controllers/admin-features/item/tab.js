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

  @tracked account_type = null;
  @tracked activation = null;
  @tracked additional_filters = null;
  @tracked address = null;
  @tracked asc = null;
  @tracked category_id = null;
  @tracked changeNamesFilter = null;
  @tracked claimed_by = null;
  @tracked created_by_id = null;
  @tracked created_from = null;
  @tracked created_through = null;
  @tracked email_type = null;
  @tracked enabled = null;
  @tracked endDate = null;
  @tracked end_date = null;
  @tracked error = null;
  @tracked field = null;
  @tracked filter = null;
  @tracked filters = null;
  @tracked flagged_by = null;
  @tracked from = null;
  @tracked from_date = null;
  @tracked group = null;
  @tracked impactRole = null;
  @tracked last_seen_at = null;
  @tracked list = null;
  @tracked locale = null;
  @tracked onlySelectedLocale = null;
  @tracked order = null;
  @tracked outdated = null;
  @tracked overridden = null;
  @tracked period = null;
  @tracked priority = null;
  @tracked q = null;
  @tracked range = null;
  @tracked reply_key = null;
  @tracked repoName = null;
  @tracked repoUrl = null;
  @tracked reviewed_by = null;
  @tracked score_type = null;
  @tracked scrollTo = null;
  @tracked searchType = null;
  @tracked sort = null;
  @tracked sort_order = null;
  @tracked startDate = null;
  @tracked start_date = null;
  @tracked status = null;
  @tracked subject = null;
  @tracked theme_id = null;
  @tracked to = null;
  @tracked to_date = null;
  @tracked topic_id = null;
  @tracked type = null;
  @tracked untranslated = null;
  @tracked user = null;
  @tracked username = null;
  @tracked uses_default = null;

  /** Counts the times a link opened the open tab with other params. */
  @tracked openings = 0;

  queryParams = [
    "account_type",
    "activation",
    "additional_filters",
    "address",
    "asc",
    "category_id",
    "changeNamesFilter",
    "claimed_by",
    "created_by_id",
    "created_from",
    "created_through",
    "email_type",
    "enabled",
    "endDate",
    "end_date",
    "error",
    "field",
    "filter",
    "filters",
    "flagged_by",
    "from",
    "from_date",
    "group",
    "impactRole",
    "last_seen_at",
    "list",
    "locale",
    "onlySelectedLocale",
    "order",
    "outdated",
    "overridden",
    "period",
    "priority",
    "q",
    "range",
    "reply_key",
    "repoName",
    "repoUrl",
    "reviewed_by",
    "score_type",
    "scrollTo",
    "searchType",
    "sort",
    "sort_order",
    "startDate",
    "start_date",
    "status",
    "subject",
    "theme_id",
    "to",
    "to_date",
    "topic_id",
    "type",
    "untranslated",
    "user",
    "username",
    "uses_default",
  ];

  #shownParams = null;

  get tabQueryParams() {
    const params = { ...this.router.currentRoute?.queryParams };
    for (const name of this.queryParams) {
      params[name] = this[name];
    }
    return params;
  }

  get #serializedParams() {
    return JSON.stringify(this.queryParams.map((name) => this[name] ?? null));
  }

  @action
  changeTabQueryParams(params) {
    for (const [name, value] of Object.entries(params)) {
      if (this.queryParams.includes(name)) {
        this[name] = value ?? null;
      }
    }
    this.#shownParams = this.#serializedParams;
  }

  /**
   * After each transition: when the open tab's params aren't the ones it
   * wrote itself, the tab opens again, as it only reads them when it opens.
   */
  paramsChanged({ sameTab }) {
    const params = this.#serializedParams;
    if (sameTab && params !== this.#shownParams) {
      this.openings++;
    }
    this.#shownParams = params;
  }
}
