import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminConfigUpcomingChangesRoute extends FeatureTabRedirectRoute {
  // Registered so in-app links carrying it keep it: an Ember transitionTo
  // (notification clicks, admin search, the setting-change warning links)
  // builds the URL from registered query params only.
  queryParams = {
    changeNamesFilter: { replace: true },
  };
}
