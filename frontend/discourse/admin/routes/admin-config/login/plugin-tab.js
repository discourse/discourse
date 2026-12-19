import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

// A login provider's settings page opens its tab in Login & authentication;
// a third-party plugin's page the redirect map doesn't list still renders
// here.
export default class AdminConfigLoginPluginTabRoute extends FeatureTabRedirectRoute {}
