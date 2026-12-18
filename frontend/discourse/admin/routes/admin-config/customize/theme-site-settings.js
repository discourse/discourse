import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminConfigThemesAndComponentsThemeSiteSettingsRoute extends FeatureTabRedirectRoute {
  featureTab = ["appearance", "themes-and-components", "theme-site-settings"];
}
