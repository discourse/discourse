import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminEmojisSettingsRoute extends FeatureTabRedirectRoute {
  featureTab = ["writing", "emoji-and-reactions", "emoji"];
}
