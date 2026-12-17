import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminFeatureTile from "discourse/admin/components/admin-feature-tile";
import { explorePages } from "discourse/admin/lib/admin-ia-explore";
import { adminIaSections } from "discourse/admin/lib/admin-ia-registry";
import { recentPages } from "discourse/lib/admin-features-pages";
import { ajax } from "discourse/lib/ajax";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";

// Spike: new features the admin hasn't opened yet.
export function exploreSuggestions(visitedUrls, limit = 3) {
  return adminIaSections()
    .flatMap((section) =>
      section.items
        .filter((item) => item.isNew && !item.shortcut)
        .map((item) => ({
          url: `/admin/features/${section.id}/${item.id}`,
          title: item.name,
          icon: item.icon,
          description: item.description,
        }))
    )
    .filter((page) => !visitedUrls.has(page.url))
    .slice(0, limit);
}

export default class AdminHome extends Component {
  @service adminFeaturesFavorites;
  @service adminFeaturesHistory;
  @service commandCenter;
  @service currentUser;

  @tracked suggestions = [];

  constructor() {
    super(...arguments);
    this.loadSuggestions();
  }

  get greeting() {
    const hour = new Date().getHours();
    const part = hour < 12 ? "morning" : hour < 18 ? "afternoon" : "evening";
    return i18n(`admin.new_navigation.home.greeting_${part}`, {
      name: this.currentUser.name || this.currentUser.username,
    });
  }

  get recent() {
    const pinned = this.adminFeaturesFavorites.pages.map((page) => page.url);
    return recentPages(this.adminFeaturesHistory.visits, {
      exclude: ["/admin", "/admin/history", ...pinned],
    });
  }

  get explore() {
    const visited = new Set(this.adminFeaturesHistory.visits.map((v) => v.url));
    return [
      ...explorePages(this.suggestions),
      ...exploreSuggestions(visited),
    ].slice(0, 4);
  }

  @action
  openSearch() {
    this.commandCenter.open({ scope: "admin" });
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
    <div class="admin-home">
      <h1 class="admin-home__greeting">{{this.greeting}}</h1>
      <DButton
        class="admin-home__search"
        @action={{this.openSearch}}
        @icon="magnifying-glass"
        @label="admin.new_navigation.home.search"
      />

      {{#each
        (array
          (hash
            id="favorites"
            title=(i18n "admin.new_navigation.home.favorites")
            pages=this.adminFeaturesFavorites.pages
          )
          (hash
            id="recent"
            title=(i18n "admin.new_navigation.home.recent")
            pages=this.recent
          )
          (hash
            id="explore"
            title=(i18n "admin.new_navigation.home.explore")
            pages=this.explore
          )
        )
        as |group|
      }}
        {{#if group.pages.length}}
          <section class="admin-home__group" data-group={{group.id}}>
            <h2 class="admin-home__group-title">{{group.title}}</h2>
            <div class="admin-home__tiles">
              {{#each group.pages as |page|}}
                <AdminFeatureTile @page={{page}} />
              {{/each}}
            </div>
          </section>
        {{/if}}
      {{/each}}
    </div>
  </template>
}
