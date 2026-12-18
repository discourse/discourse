import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

// HTML or CSS: the tab's `field` (HTML is its default).
export default class AdminCustomizeEmailStyleEditRoute extends FeatureTabRedirectRoute {
  featureTab = ["your-site", "email-settings", "appearance"];

  extraQueryParams(transition) {
    const field = transition.to.params.field_name;
    return { field: field === "html" ? null : field };
  }
}
