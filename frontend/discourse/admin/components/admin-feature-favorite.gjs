import Component from "@glimmer/component";
import { service } from "@ember/service";
import { currentAdminPage } from "discourse/admin/lib/admin-ia-page";

// Spike: star the current admin page (a page of cards or a tab).
export default class AdminFeatureFavorite extends Component {
  @service adminFeaturesFavorites;
  @service router;

  toggle = async () => {
    if (this.isFavorite) {
      return this.adminFeaturesFavorites.remove(this.router.currentURL);
    }
    return this.adminFeaturesFavorites.add(await currentAdminPage(this.router));
  };

  get isFavorite() {
    return this.adminFeaturesFavorites.has(this.router.currentURL);
  }

  <template>
    <@actions.Default
      class="admin-feature-favorite {{if this.isFavorite '--active'}}"
      @action={{this.toggle}}
      @icon={{if this.isFavorite "star" "far-star"}}
      @iconOnly={{true}}
      @label={{if
        this.isFavorite
        "admin.new_navigation.favorite.added"
        "admin.new_navigation.favorite.add"
      }}
    />
  </template>
}
