import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { service } from "@ember/service";
import ReviewableSettings from "discourse/components/reviewable/settings";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

// Spike: Moderation › Review › Settings is today's /review/settings
// priorities form, inside the admin.
export default class AdminFeatureReviewSettings extends Component {
  @service store;

  @tracked settings = null;

  constructor() {
    super(...arguments);
    this.load();
  }

  async load() {
    try {
      this.settings = await this.store.find("reviewable-settings");
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <DConditionalLoadingSpinner @condition={{eq this.settings null}}>
      <ReviewableSettings @settings={{this.settings}} />
    </DConditionalLoadingSpinner>
  </template>
}
