import { tracked } from "@glimmer/tracking";
import Controller from "@ember/controller";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DiscourseURL, { applyQueryParams } from "discourse/lib/url";

export default class AdminEmailTemplatesIndexController extends Controller {
  @service router;

  @tracked showOverridenOnly = false;

  @action
  toggleOverridenOnly() {
    this.showOverridenOnly = !this.showOverridenOnly;

    // `overridden` is deliberately not a registered query param, so sync the
    // URL without a transition, preserving the search input's `filter` param
    DiscourseURL.replaceState(
      applyQueryParams(this.router.currentURL, {
        overridden: this.showOverridenOnly && "true",
      })
    );
  }
}
