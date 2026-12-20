import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { service } from "@ember/service";
import ReviewableSettings from "discourse/components/reviewable/settings";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

/**
 * Today's review priorities form (/review/settings) in the Moderation ›
 * Review › Settings tab.
 */
export default class AdminFeatureReviewSettings extends Component {
  @service store;

  @tracked settings = null;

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
      <ReviewableSettings @settings={{this.settings}} />
    </DConditionalLoadingSpinner>
  </template>
}
