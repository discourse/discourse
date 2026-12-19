import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

// /admin/users/list/:filter opens Members › Users › All users with that list
// (its `list` query param; active is the default) and today's filters.
export default class AdminUsersListShowRoute extends FeatureTabRedirectRoute {
  queryParams = {
    username: { replace: true },
    filter: { replace: true },
    order: { replace: true },
    asc: { replace: true },
    account_type: { replace: true },
    activation: { replace: true },
  };
}
