import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import ReviewableSettings from "discourse/components/reviewable/settings";

// Spike: Review › Settings is today's /review/settings
// priorities form, inside the admin.
export default class AdminFeatureReviewSettings extends Component {
  @service store;

  @tracked settings = null;

  @action
  async load() {
    this.settings = await this.store.find("reviewable-settings");
  }

  <template>
    <AdminLoadedContent @load={{this.load}} @loaded={{this.settings}}>
      <ReviewableSettings @settings={{this.settings}} />
    </AdminLoadedContent>
  </template>
}
