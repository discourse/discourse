import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminConfigThemesAndComponentsThemesRoute extends FeatureTabRedirectRoute {
  featureTab = ["appearance", "themes-and-components", "themes"];
}
