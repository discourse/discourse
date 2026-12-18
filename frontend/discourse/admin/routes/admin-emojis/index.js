import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";

export default class AdminEmojisIndexRoute extends FeatureTabRedirectRoute {
  featureTab = ["writing", "emoji-and-reactions", "emoji"];
}
