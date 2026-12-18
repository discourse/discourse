import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminPermalinksSettingsRoute extends FeatureTabRedirectRoute {
  featureTab = ["site", "tracking-and-seo", "permalinks"];
}
