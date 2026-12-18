import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminEmailPreviewDigestLegacyRoute extends FeatureTabRedirectRoute {
  featureTab = ["your-site", "email-settings", "preview"];
}
