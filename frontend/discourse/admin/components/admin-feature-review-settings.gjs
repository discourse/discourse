import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { getOwner } from "@ember/owner";
import { service } from "@ember/service";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";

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

  @action
  async load() {
    this.settings = await this.store.find("reviewable-settings");
  }

  <template>
    <AdminLoadedContent @load={{this.load}} @loaded={{this.settings}}>
      <this.ReviewableSettings @settings={{this.settings}} />
    </AdminLoadedContent>
  </template>
}
