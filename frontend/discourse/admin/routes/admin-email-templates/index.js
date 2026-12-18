import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminEmailTemplatesIndexRoute extends FeatureTabRedirectRoute {
  featureTab = ["site", "email-settings", "templates"];
}
