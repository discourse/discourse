import Controller, { inject as controller } from "@ember/controller";
import { service } from "@ember/service";
import { currentFeatureTrail } from "discourse/admin/components/admin-feature-breadcrumbs";

export default class AdminPluginsShowDiscourseAiFeaturesIndex extends Controller {
  @service currentUser;
  @service router;

  @controller("adminPlugins.show.discourse-ai-features") features;

  // AI › Overview shows this list in the feature's header and tabs.
  get inFeature() {
    return Boolean(
      currentFeatureTrail({
        currentUser: this.currentUser,
        router: this.router,
      })
    );
  }
}
