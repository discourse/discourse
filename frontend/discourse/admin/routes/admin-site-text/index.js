import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminSiteTextIndexRoute extends FeatureTabRedirectRoute {
  featureTab = ["site", "localization", "site-texts"];
}
