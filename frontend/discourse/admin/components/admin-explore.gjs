import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminFeatureTile from "discourse/admin/components/admin-feature-tile";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import { loadExplorePages } from "discourse/admin/lib/admin-ia-explore";
import getURL from "discourse/lib/get-url";
import { i18n } from "discourse-i18n";

// Spike: the Explore page: every feature that's off or not used yet (Home shows
// the first three), then a way to browse them all.
export default class AdminExplore extends Component {
  @service currentUser;

  @tracked pages = null;

  allFeaturesUrl = getURL("/admin/features");

  @action
  async load() {
    this.pages = await loadExplorePages(this.currentUser);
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
