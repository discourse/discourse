import { tracked } from "@glimmer/tracking";
import Controller from "@ember/controller";
import { action } from "@ember/object";
import { service } from "@ember/service";

export default class AdminWhatsNewController extends Controller {
  @service siteSettings;

  /** @type {string | null} */
  @tracked scrollTo = null;
  queryParams = ["scrollTo"];

  // Updates owns the version while the new admin navigation is on; today the
  // dashboard's System section shows it.
  get showsVersion() {
    return this.siteSettings.admin_new_navigation;
  }

  @action
  checkForUpdates() {
    this.checkFeaturesCallback?.({ forceRefresh: true });
  }

  @action
  bindCheckFeatures(checkFeaturesCallback) {
    this.checkFeaturesCallback = checkFeaturesCallback;
  }
}
