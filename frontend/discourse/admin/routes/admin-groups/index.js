import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminGroupsIndexRoute extends FeatureTabRedirectRoute {
  featureTab = ["members", "groups", "all-groups"];
}
