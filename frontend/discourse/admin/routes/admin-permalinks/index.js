import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminPermalinksIndexRoute extends FeatureTabRedirectRoute {
  featureTab = ["organize-and-publish", "tracking-and-seo", "permalinks"];
}
