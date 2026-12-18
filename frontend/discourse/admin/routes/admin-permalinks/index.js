import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminPermalinksIndexRoute extends FeatureTabRedirectRoute {
  featureTab = ["site", "tracking-and-seo", "permalinks"];
}
