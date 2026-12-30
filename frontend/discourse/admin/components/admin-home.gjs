import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminFeatureTile from "discourse/admin/components/admin-feature-tile";
import AdminHomeShortcuts, {
  homeShortcutUrls,
} from "discourse/admin/components/admin-home-shortcuts";
import { recentOnHome } from "discourse/admin/lib/admin-ia-recent";
import AdminDashboard from "discourse/admin/models/admin-dashboard";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import DShortcut from "discourse/ui-kit/d-shortcut";
import { i18n } from "discourse-i18n";

// Spike: the admin Home: search, a row of pills, then the pages used most
// lately (PM post 438).
export default class AdminHome extends Component {
  @service adminFeaturesFavorites;
  @service adminFeaturesHistory;
  @service commandCenter;
  @service currentUser;
  @service router;

  @tracked pagesLoaded = false;
  @tracked problemCount = 0;

  recentUrl = getURL("/admin/history");

  constructor() {
    super(...arguments);
    this.loadPages();
  }

  @cached
  get recent() {
    return recentOnHome({
      user: this.currentUser,
      visits: this.adminFeaturesHistory.visits,
      favorites: this.adminFeaturesFavorites,
      linked: homeShortcutUrls(this.currentUser, this.router),
      router: this.router,
    });
  }

  @action
  openSearch() {
    this.commandCenter.open({ scope: "admin" });
  }

  // Everything shows at once, so nothing moves as you reach for it. Without
  // its history there's no Recent; Recent activity says why it can't load.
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

        {{#if this.recent.length}}
          <section class="admin-home__group" data-group="recent">
            <h2 class="admin-home__group-title"><a
                href={{this.recentUrl}}
              >{{i18n "admin.new_navigation.home.recent"}}</a></h2>
            <div class="admin-feature-grid">
              {{#each this.recent key="url" as |page|}}
                <AdminFeatureTile @page={{page}} />
              {{/each}}
            </div>
          </section>
        {{/if}}
      {{/if}}
    </div>
  </template>
}
