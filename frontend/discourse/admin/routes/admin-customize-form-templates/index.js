import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminCustomizeFormTemplatesIndexRoute extends FeatureTabRedirectRoute {
  featureTab = ["community", "composer", "form-templates"];
}
