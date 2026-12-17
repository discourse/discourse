import Component from "@glimmer/component";
import { service } from "@ember/service";
import AdminFeatureTile from "discourse/admin/components/admin-feature-tile";
import AdminHomeActions from "discourse/admin/components/admin-home-actions";
import AdminSearch from "discourse/admin/components/admin-search";
import { ADMIN_IA_SECTIONS } from "discourse/admin/lib/admin-ia";
import { recentPages } from "discourse/lib/admin-features-pages";
import { i18n } from "discourse-i18n";

// Spike: suggestions until Explore has real signals: new features the admin
// hasn't opened yet.
export function exploreSuggestions(visitedUrls, limit = 3) {
  return ADMIN_IA_SECTIONS.flatMap((section) =>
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
  @service currentUser;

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
      exclude: ["/admin/home", "/admin/history", ...pinned],
    });
  }

  get explore() {
    const visited = new Set(this.adminFeaturesHistory.visits.map((v) => v.url));
    return exploreSuggestions(visited);
  }

  <template>
    <div class="admin-home">
      <h1 class="admin-home__greeting">{{this.greeting}}</h1>
      <div class="admin-home__search">
        <AdminSearch as |filter|>
          <AdminHomeActions @filter={{filter}} />
        </AdminSearch>
      </div>

      {{#each
        (array
          (hash
            title=(i18n "admin.new_navigation.home.favorites")
            pages=this.adminFeaturesFavorites.pages
          )
          (hash
            title=(i18n "admin.new_navigation.home.recent") pages=this.recent
          )
          (hash
            title=(i18n "admin.new_navigation.home.explore") pages=this.explore
          )
        )
        as |group|
      }}
        {{#if group.pages.length}}
          <section class="admin-home__group">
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
