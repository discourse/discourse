import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminProblemChecksIndexRoute extends FeatureTabRedirectRoute {
  featureTab = ["advanced", "problem-checks", "checks"];
}
