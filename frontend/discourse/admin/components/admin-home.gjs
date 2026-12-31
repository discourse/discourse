import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminFeatureGrid from "discourse/admin/components/admin-feature-grid";
import AdminHomeShortcuts, {
  homeShortcutUrls,
} from "discourse/admin/components/admin-home-shortcuts";
import { exploreFeatures } from "discourse/admin/lib/admin-ia-explore";
import { recentOnHome } from "discourse/admin/lib/admin-ia-recent";
import AdminDashboard from "discourse/admin/models/admin-dashboard";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import DShortcut from "discourse/ui-kit/d-shortcut";
import { i18n } from "discourse-i18n";

const EXPLORE_LIMIT = 6;

// Spike: the admin Home: search, pills for what you know (those always
// there, then the features used most lately), then cards for features to
// explore (PM posts 445 and 448).
export default class AdminHome extends Component {
  @service adminFeatureToggles;
  @service adminFeaturesFavorites;
  @service adminFeaturesHistory;
  @service commandCenter;
  @service currentUser;
  @service router;

  @tracked pagesLoaded = false;
  @tracked problemCount = 0;

  featuresUrl = getURL("/admin/features");

  constructor() {
    super(...arguments);
    this.loadPages();
  }

  // Where the pills always there lead.
  get linked() {
    return homeShortcutUrls(this.currentUser, this.router);
  }

  @cached
  get recent() {
    return recentOnHome({
      user: this.currentUser,
      visits: this.adminFeaturesHistory.visits,
      favorites: this.adminFeaturesFavorites,
      linked: this.linked,
      router: this.router,
      toggles: this.adminFeatureToggles,
    });
  }

  get explore() {
    return exploreFeatures({
      user: this.currentUser,
      known: [
        ...this.linked.map((url) => ({ url })),
        ...this.recent,
        ...this.adminFeaturesFavorites.pages,
      ],
      router: this.router,
    }).slice(0, EXPLORE_LIMIT);
  }

  @action
  openSearch() {
    this.commandCenter.open({ scope: "admin" });
  }

  // Everything shows at once, so nothing moves as you reach for it. Without
  // its history there are no recent pages; Recent activity says why.
  // Favorites say so themselves.
  async loadPages() {
    await Promise.allSettled([
      this.adminFeaturesHistory.load(),
      this.adminFeaturesFavorites.load(),
      this.loadProblemCount(),
    ]);
    this.pagesLoaded = true;
  }

  // The stored problems, without running the checks. Problem checks says why
  // they can't load.
  async loadProblemCount() {
    this.problemCount = (await AdminDashboard.fetch()).problems?.length ?? 0;
  }

  <template>
    <div class="admin-home">
      <h1 class="sr-only">{{i18n "admin.new_navigation.home.title"}}</h1>
      <DShortcut @keys="mod+k" as |shortcut|>
        <DButton
          aria-keyshortcuts={{shortcut.aria}}
          class="admin-home__search"
          @action={{this.openSearch}}
          @icon="magnifying-glass"
          @label="admin.new_navigation.home.search"
        >
          <shortcut.Kbd />
        </DButton>
      </DShortcut>

      {{#if this.pagesLoaded}}
        <AdminHomeShortcuts
          @problemCount={{this.problemCount}}
          @recent={{this.recent}}
        />

        {{#if this.explore.length}}
          <section class="admin-home__group" data-group="explore">
            <h2 class="admin-home__group-title">{{i18n
                "admin.new_navigation.home.explore"
              }}</h2>
            <AdminFeatureGrid @items={{this.explore}} />
            <DButton
              class="btn-default btn-small admin-home__shortcut --explore-more"
              @href={{this.featuresUrl}}
              @label="admin.new_navigation.home.explore_more"
            />
          </section>
        {{/if}}
      {{/if}}
    </div>
  </template>
}
