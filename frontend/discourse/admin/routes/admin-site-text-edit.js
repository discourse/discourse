import Route from "@ember/routing/route";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";

export default class AdminSiteTextEditRoute extends Route {
  @service router;

  queryParams = {
    locale: { replace: true },
    themeId: { replace: true },
  };

  #backUrl = null;

  // Opened from the feature tab, the way back is that tab, search included.
  beforeModel(transition) {
    this.#backUrl = transition.from?.name?.startsWith("adminFeatures.")
      ? this.router.currentURL
      : null;
  }

  async model(params) {
    const result = await ajax(
      `/admin/customize/site_texts/${params.id}?locale=${params.locale}`
    );

    return this.store.createRecord("site-text", result.site_text);
  }

  setupController(controller, siteText) {
    const locales = this.siteSettings.available_locales;

    const localeFullName = locales.find((locale) => {
      return locale.value === controller.locale;
    }).name;

    controller.resetTextarea();
    controller.setProperties({
      siteText,
      saved: false,
      localeFullName,
      backUrl: this.#backUrl,
    });
  }
}
