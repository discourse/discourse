import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminWhatsNew extends FeatureTabRedirectRoute {
  queryParams = { scrollTo: { replace: true } };
}
