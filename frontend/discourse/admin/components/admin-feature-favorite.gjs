import Component from "@glimmer/component";
import { service } from "@ember/service";
import { pageForRoute } from "discourse/admin/lib/admin-ia-page";

// Spike: star the current admin page (a feature or one of its tabs).
export default class AdminFeatureFavorite extends Component {
  @service adminFeaturesFavorites;
  @service router;

  toggle = () => this.adminFeaturesFavorites.toggle(this.page);

  get page() {
    return {
      ...pageForRoute(this.router.currentRoute),
      url: this.router.currentURL,
    };
  }

  get isFavorite() {
    return this.adminFeaturesFavorites.has(this.page.url);
  }

  <template>
    <@actions.Default
      class="admin-feature-favorite {{if this.isFavorite '--active'}}"
      @action={{this.toggle}}
      @icon={{if this.isFavorite "star" "far-star"}}
      @label={{if
        this.isFavorite
        "admin.new_navigation.favorite.added"
        "admin.new_navigation.favorite.add"
      }}
    />
  </template>
}
