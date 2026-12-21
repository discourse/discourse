import Component from "@glimmer/component";
import { service } from "@ember/service";
import {
  currentAdminPage,
  favoriteUrls,
} from "discourse/admin/lib/admin-ia-page";

// Spike: star the current admin page (a feature or one of its tabs).
export default class AdminFeatureFavorite extends Component {
  @service adminFeaturesFavorites;
  @service router;

  toggle = async () => {
    if (this.savedUrl) {
      return this.adminFeaturesFavorites.remove(this.savedUrl);
    }
    return this.adminFeaturesFavorites.add(await currentAdminPage(this.router));
  };

  // The URL this page is starred under, if it is.
  get savedUrl() {
    return favoriteUrls(this.router).find((url) =>
      this.adminFeaturesFavorites.has(url)
    );
  }

  get isFavorite() {
    return Boolean(this.savedUrl);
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
