import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

// A login provider's settings page opens its tab in Login providers; a
// third-party plugin's page without a tab still renders here.
export default class AdminConfigLoginPluginTabRoute extends FeatureTabRedirectRoute {
  ownPageOnly = true;
}
