import Component from "@glimmer/component";
import { action } from "@ember/object";
import { schedule } from "@ember/runloop";
import { service } from "@ember/service";
import AdminWhatsNewVersion from "discourse/admin/components/admin-whats-new-version";
import DashboardNewFeatures from "discourse/admin/components/dashboard-new-features";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

/**
 * Updates › What's new in its feature tab: today's page, with "Check for
 * updates" as the tab's action. `scrollTo` (from notifications) still
 * scrolls to a feature.
 */
export default class AdminFeatureWhatsNew extends Component {
  @service currentUser;

  #checkFeatures;

  constructor() {
    super(...arguments);
    // the sidebar has already read it in this render
    schedule("afterRender", () =>
      this.currentUser.set("has_unseen_features", false)
    );
  }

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
    <AdminWhatsNewVersion />
    <DashboardNewFeatures
      @onCheckForFeatures={{this.bindCheckFeatures}}
      @scrollTo={{@queryParams.scrollTo}}
    />
  </template>
}
