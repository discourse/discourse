import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { service } from "@ember/service";
import AdminFeatureTile from "discourse/admin/components/admin-feature-tile";
import {
  exploreList,
  loadExploreSuggestions,
} from "discourse/admin/lib/admin-ia-explore";
import getURL from "discourse/lib/get-url";
import { i18n } from "discourse-i18n";

// Spike: the Explore page (Home shows its first three): the server's suggestions
// (features switched off, searches without results, the setup wizard), then
// new features this staff member hasn't opened, then a way to browse them all.
export default class AdminExplore extends Component {
  @service adminFeaturesHistory;
  @service currentUser;
  @service router;

  @tracked suggestions = [];

  allFeaturesUrl = getURL("/admin/features");

  constructor() {
    super(...arguments);
    this.loadSuggestions();
  }

  get pages() {
    return exploreList(this.suggestions, {
      user: this.currentUser,
      visits: this.adminFeaturesHistory.visits,
      router: this.router,
    });
  }

  async loadSuggestions() {
    this.suggestions = await loadExploreSuggestions();
  }

  <template>
    <div class="admin-explore">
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
      <a class="admin-explore__all" href={{this.allFeaturesUrl}}>{{i18n
          "admin.new_navigation.explore_page.all_features"
        }}</a>
    </div>
  </template>
}
