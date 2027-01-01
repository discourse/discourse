import Route from "@ember/routing/route";
import { service } from "@ember/service";
import { adminPageRoute } from "discourse/admin/lib/admin-detail-routes";

export default class AdminCustomizeColorsShowRoute extends Route {
  @service router;
  @service siteSettings;

  beforeModel(transition) {
    transition.abort();
    const { route, models } = adminPageRoute(
      "adminConfig.colorPalettes.show",
      [transition.to.params.scheme_id],
      this.siteSettings
    );
    this.router.replaceWith(route, ...models);
  }
}
