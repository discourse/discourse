import AdminNewNavigationRoute from "discourse/admin/lib/admin-new-navigation-route";

export default class AdminFeaturesRoute extends AdminNewNavigationRoute {
  allowModerators = true;
}
