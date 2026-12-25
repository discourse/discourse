import Controller, { inject as controller } from "@ember/controller";
import { service } from "@ember/service";
import { currentFeatureTrail } from "discourse/admin/lib/admin-ia-feature-trail";

export default class AdminPluginsShowDiscourseAiFeaturesIndex extends Controller {
  @service currentUser;
  @service router;
  @service siteSettings;

  @controller("adminPlugins.show.discourse-ai-features") features;

  // AI › Overview shows this list under the feature's header.
  get inFeature() {
    const { currentUser, router, siteSettings } = this;
    return Boolean(currentFeatureTrail({ currentUser, router, siteSettings }));
  }
}
