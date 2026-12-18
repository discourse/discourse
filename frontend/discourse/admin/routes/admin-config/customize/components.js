import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminConfigThemesAndComponentsComponentsRoute extends FeatureTabRedirectRoute {
  featureTab = ["appearance", "themes-and-components", "components"];
}
