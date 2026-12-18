import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminEmojisSettingsRoute extends FeatureTabRedirectRoute {
  featureTab = ["community", "emoji-and-reactions", "emoji"];
}
