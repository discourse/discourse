import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { service } from "@ember/service";
import AdminFeatureTile from "discourse/admin/components/admin-feature-tile";
import { featureUrl } from "discourse/admin/lib/admin-ia-destination";
import { explorePages } from "discourse/admin/lib/admin-ia-explore";
import { visibleAdminIaSections } from "discourse/admin/lib/admin-ia-registry";
import { ajax } from "discourse/lib/ajax";
import getURL from "discourse/lib/get-url";
import { i18n } from "discourse-i18n";

// Spike: new features this staff member can use and hasn't opened yet.
export function exploreSuggestions(user, visitedUrls, limit = 3) {
  return visibleAdminIaSections(user)
    .flatMap((section) =>
      section.items
        .filter((item) => item.isNew && !item.shortcut)
        .map((item) => ({
          url: featureUrl(item),
          title: item.name,
          icon: item.icon,
          description: item.description,
        }))
    )
    .filter((page) => !visitedUrls.has(page.url))
    .slice(0, limit);
}

// Spike: the Explore page (Home's Explore card): the server's suggestions
// (features switched off, searches without results, the setup wizard), then
// new features this staff member hasn't opened, then a way to browse them all.
export default class AdminExplore extends Component {
  @service adminFeaturesHistory;
  @service currentUser;

  @tracked suggestions = [];

  allFeaturesUrl = getURL("/admin/features");

  constructor() {
    super(...arguments);
    this.loadSuggestions();
  }

  get pages() {
    const visited = new Set(this.adminFeaturesHistory.visits.map((v) => v.url));
    return [
      ...explorePages(this.suggestions),
      ...exploreSuggestions(this.currentUser, visited, 6),
    ];
  }

  async loadSuggestions() {
    try {
      const result = await ajax("/admin/features/explore.json");
      this.suggestions = result.suggestions;
    } catch {
      // Explore still shows new features without the suggestions.
    }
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
