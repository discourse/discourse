import { tracked } from "@glimmer/tracking";
import Controller from "@ember/controller";
import { action } from "@ember/object";

/**
 * Query params of the page a feature tab embeds, so its filters are in the
 * tab's URL. The page reads them in `@queryParams` and changes them through
 * `@onChangeQueryParams`; each param it uses has to be declared here.
 */
export default class AdminFeaturesItemTabController extends Controller {
  @tracked type = null;

  queryParams = ["type"];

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
