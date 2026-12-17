import Component from "@glimmer/component";
import { action } from "@ember/object";
import DashboardNewFeatures from "discourse/admin/components/dashboard-new-features";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

// Spike: Your site › Updates › What's new is today's What's new page, with
// "Check for updates" as the tab's action.
export default class AdminFeatureWhatsNew extends Component {
  #checkFeatures;

  @action
  bindCheckFeatures(checkFeatures) {
    this.#checkFeatures = checkFeatures;
  }

  @action
  checkForUpdates() {
    this.#checkFeatures?.({ forceRefresh: true });
  }

  <template>
    <DPageSubheader @titleLabel={{i18n "admin.config.whats_new.title"}}>
      <:actions as |actions|>
        <actions.Primary
          @action={{this.checkForUpdates}}
          @label="admin.new_features.check_for_updates"
        />
      </:actions>
    </DPageSubheader>
    <DashboardNewFeatures @onCheckForFeatures={{this.bindCheckFeatures}} />
  </template>
}
