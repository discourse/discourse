import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminFeatureTile from "discourse/admin/components/admin-feature-tile";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import { explorePages } from "discourse/admin/lib/admin-ia-explore";
import getURL from "discourse/lib/get-url";
import { i18n } from "discourse-i18n";

// Spike: the Explore page: the features outside Home's Recent in this week's
// order (Home shows the first three), then a way to browse them by section.
export default class AdminExplore extends Component {
  @service adminFeaturesHistory;
  @service currentUser;
  @service router;

  @tracked pages = null;

  allFeaturesUrl = getURL("/admin/features");

  @action
  async load() {
    try {
      await this.adminFeaturesHistory.load();
    } catch {
      // Recent activity says why it can't load.
    }
    this.pages = explorePages({
      user: this.currentUser,
      visits: this.adminFeaturesHistory.visits,
      router: this.router,
    });
  }

  <template>
    <div class="admin-explore">
      <AdminLoadedContent @load={{this.load}} @loaded={{this.pages}}>
        {{#if this.pages.length}}
          <div class="admin-feature-grid">
            {{#each this.pages as |page|}}
              <AdminFeatureTile @page={{page}} />
            {{/each}}
          </div>
        {{else}}
          <p class="admin-explore__empty">{{i18n
              "admin.new_navigation.explore_page.empty"
            }}</p>
        {{/if}}
      </AdminLoadedContent>
      <a class="admin-explore__all" href={{this.allFeaturesUrl}}>{{i18n
          "admin.new_navigation.explore_page.all_features"
        }}</a>
    </div>
  </template>
}
