import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminWebHooksIndexRoute extends FeatureTabRedirectRoute {
  featureTab = ["developers", "webhooks", "settings"];
}
