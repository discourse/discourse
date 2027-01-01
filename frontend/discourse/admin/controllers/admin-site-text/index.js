import { tracked } from "@glimmer/tracking";
import Controller from "@ember/controller";
import { action } from "@ember/object";
import { disableImplicitInjections } from "discourse/lib/implicit-injections";

const URL_NAMES = { theme_id: "themeId" };

@disableImplicitInjections
export default class AdminSiteTextIndexController extends Controller {
  /** @type {number | string | null} */
  @tracked themeId = null;
  @tracked locale;
  @tracked q;
  @tracked overridden;
  @tracked outdated;
  @tracked untranslated;
  @tracked onlySelectedLocale;

  queryParams = [
    { themeId: "theme_id" },
    "q",
    "overridden",
    "outdated",
    "locale",
    "untranslated",
    "onlySelectedLocale",
  ];

  get queryParamValues() {
    return {
      theme_id: this.themeId,
      q: this.q,
      overridden: this.overridden,
      outdated: this.outdated,
      locale: this.locale,
      untranslated: this.untranslated,
      onlySelectedLocale: this.onlySelectedLocale,
    };
  }

  @action
  changeQueryParams(params) {
    for (const [name, value] of Object.entries(params)) {
      this[URL_NAMES[name] ?? name] = value;
    }
  }
}
