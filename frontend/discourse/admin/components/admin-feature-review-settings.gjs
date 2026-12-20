import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { getOwner } from "@ember/owner";
import { service } from "@ember/service";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

/**
 * Today's review priorities form (/review/settings) in the Moderation ›
 * Review › Settings tab. The form is resolved by name, not imported (see
 * `admin-feature-review-queue`).
 */
export default class AdminFeatureReviewSettings extends Component {
  @service store;

  @tracked settings = null;

  ReviewableSettings = getOwner(this).resolveRegistration(
    "component:reviewable/settings"
  );

  constructor() {
    super(...arguments);
    this.#load();
  }

  get loading() {
    return this.settings === null;
  }

  async #load() {
    try {
      this.settings = await this.store.find("reviewable-settings");
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <DConditionalLoadingSpinner @condition={{this.loading}}>
      <this.ReviewableSettings @settings={{this.settings}} />
    </DConditionalLoadingSpinner>
  </template>
}
