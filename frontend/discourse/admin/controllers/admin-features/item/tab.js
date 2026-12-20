import { tracked } from "@glimmer/tracking";
import Controller from "@ember/controller";
import { action } from "@ember/object";

/**
 * Query params of the page a feature tab embeds, so its filters are in the
 * tab's URL. The page reads them in `@queryParams` and changes them through
 * `@onChangeQueryParams`; each param it uses has to be declared here.
 */
export default class AdminFeaturesItemTabController extends Controller {
  @tracked account_type = null;
  @tracked activation = null;
  @tracked asc = null;
  @tracked changeNamesFilter = null;
  @tracked created_by_id = null;
  @tracked created_from = null;
  @tracked created_through = null;
  @tracked email_type = null;
  @tracked end_date = null;
  @tracked enabled = null;
  @tracked field = null;
  @tracked filter = null;
  @tracked filters = null;
  @tracked impactRole = null;
  @tracked last_seen_at = null;
  @tracked list = null;
  @tracked locale = null;
  @tracked onlySelectedLocale = null;
  @tracked order = null;
  @tracked outdated = null;
  @tracked overridden = null;
  @tracked period = null;
  @tracked q = null;
  @tracked range = null;
  @tracked repoName = null;
  @tracked repoUrl = null;
  @tracked scrollTo = null;
  @tracked searchType = null;
  @tracked sort = null;
  @tracked start_date = null;
  @tracked status = null;
  @tracked theme_id = null;
  @tracked type = null;
  @tracked untranslated = null;
  @tracked username = null;
  @tracked uses_default = null;

  queryParams = [
    "account_type",
    "activation",
    "asc",
    "changeNamesFilter",
    "created_by_id",
    "created_from",
    "created_through",
    "email_type",
    "end_date",
    "enabled",
    "field",
    "filter",
    "filters",
    "impactRole",
    "last_seen_at",
    "list",
    "locale",
    "onlySelectedLocale",
    "order",
    "outdated",
    "overridden",
    "period",
    "q",
    "range",
    "repoName",
    "repoUrl",
    "scrollTo",
    "searchType",
    "sort",
    "start_date",
    "status",
    "theme_id",
    "type",
    "untranslated",
    "username",
    "uses_default",
  ];

  get tabQueryParams() {
    return Object.fromEntries(
      this.queryParams.map((name) => [name, this[name]])
    );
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
