import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminEmailPreviewDigestLegacyRoute extends FeatureTabRedirectRoute {
  featureTab = ["site", "email-settings", "preview"];
}
