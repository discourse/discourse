import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminFeatureTile from "discourse/admin/components/admin-feature-tile";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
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

  @tracked suggestions = null;

  allFeaturesUrl = getURL("/admin/features");

  get pages() {
    return exploreList(this.suggestions, {
      user: this.currentUser,
      visits: this.adminFeaturesHistory.visits,
      router: this.router,
    });
  }

  // Without a history no feature counts as opened, so all new ones show.
  @action
  async load() {
    const suggestions = loadExploreSuggestions();
    try {
      await this.adminFeaturesHistory.load();
    } catch {
      // Recent activity says why it can't load.
    }
    this.suggestions = await suggestions;
  }

  <template>
    <div class="admin-explore">
      <AdminLoadedContent @load={{this.load}} @loaded={{this.suggestions}}>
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
