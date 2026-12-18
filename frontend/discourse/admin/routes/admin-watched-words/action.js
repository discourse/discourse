import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

// Each action is a tab, named like the action with dashes.
export default class AdminWatchedWordsActionRoute extends FeatureTabRedirectRoute {
  beforeModel(transition) {
    const tab = transition.to.params.action_id.replaceAll("_", "-");
    this.featureTab = ["moderation", "watched-words", tab];
    super.beforeModel(transition);
  }
}
