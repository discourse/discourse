import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

// /admin/users/list/:filter opens People › Users › All users with that list
// (its `list` query param; active is the default) and today's filters.
export default class AdminUsersListShowRoute extends FeatureTabRedirectRoute {
  featureTab = ["members", "users", "all-users"];

  queryParams = {
    username: { replace: true },
    filter: { replace: true },
    order: { replace: true },
    asc: { replace: true },
    account_type: { replace: true },
    activation: { replace: true },
  };

  extraQueryParams(transition) {
    const list = transition.to.params.filter;
    return { list: list === "active" ? null : list };
  }
}
