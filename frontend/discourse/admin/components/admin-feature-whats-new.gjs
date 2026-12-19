import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { schedule } from "@ember/runloop";
import { service } from "@ember/service";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import AdminVersionStatus from "discourse/admin/components/admin-version-status";
import DashboardNewFeatures from "discourse/admin/components/dashboard-new-features";
import { ajax } from "discourse/lib/ajax";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

// Spike: Your site › Updates › What's new is the installed version and
// whether it's up to date (Updates owns them, OV3) above today's What's new
// page, with "Check for updates" as the tab's action; `scrollTo` (from
// notifications) still scrolls to a feature.
export default class AdminFeatureWhatsNew extends Component {
  @service currentUser;

  @tracked version = null;

  #checkFeatures;

  constructor() {
    super(...arguments);
    // The sidebar already read it in this render.
    schedule("afterRender", () =>
      this.currentUser.set("has_unseen_features", false)
    );
    this.loadVersion();
  }

  async loadVersion() {
    try {
      this.version = await ajax("/admin/version_check.json");
    } catch {
      // What's new still lists the features.
    }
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
    {{#if this.version}}
      <AdminConfigAreaCard
        class="admin-feature-whats-new__version"
        @heading="admin.dashboard.version"
      >
        <:content>
          <AdminVersionStatus @version={{this.version}} />
        </:content>
      </AdminConfigAreaCard>
    {{/if}}
    <DashboardNewFeatures
      @onCheckForFeatures={{this.bindCheckFeatures}}
      @scrollTo={{@queryParams.scrollTo}}
    />
  </template>
}
