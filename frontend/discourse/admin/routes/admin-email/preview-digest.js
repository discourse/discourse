import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminEmailPreviewDigestRoute extends FeatureTabRedirectRoute {
  featureTab = ["site", "email-settings", "preview"];
}
