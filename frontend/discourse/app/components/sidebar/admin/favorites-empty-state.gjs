import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

// Spike: the new admin navigation's Favorites, before anything is starred.
const FavoritesEmptyState = <template>
  <p class="sidebar-section-empty-state admin-favorites-empty-state">
    {{dIcon "star"}}
    {{i18n "admin.new_navigation.favorite.empty"}}
  </p>
</template>;

export default FavoritesEmptyState;
