import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminFeatureTile from "discourse/admin/components/admin-feature-tile";
import AdminHomeProblems from "discourse/admin/components/admin-home-problems";
import { explorePages } from "discourse/admin/lib/admin-ia-explore";
import { recentOnHome } from "discourse/admin/lib/admin-ia-recent";
import { findAdminIaFeature } from "discourse/admin/lib/admin-ia-registry";
import { versionStatus } from "discourse/admin/lib/version-status";
import VersionCheck from "discourse/admin/models/version-check";
import { ajax } from "discourse/lib/ajax";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import DShortcut from "discourse/ui-kit/d-shortcut";
import { i18n } from "discourse-i18n";

const COMMUNITY_SUPPORT_URL = "https://meta.discourse.org";

const EXPLORE_LIMIT = 3;

const homeKey = (name) => `admin.new_navigation.home.${name}`;

// A card for one of Updates' tabs (What's new, Upcoming changes), if this
// staff member can open it.
function updatesCard(user, tabId, key, icon) {
  const item = findAdminIaFeature("updates", user)?.item;
  if (!item?.tabs?.some((tab) => tab.id === tabId)) {
    return;
  }
  return {
    url: `/admin/features/updates/${tabId}`,
    title: i18n(homeKey(`${key}.title`)),
    description: i18n(homeKey(`${key}.description`)),
    icon,
  };
}

// Spike: the admin Home: search, problems that need attention, the pages used
// most lately, then this week's features from Explore with what's new,
// upcoming changes and support after them.
export default class AdminHome extends Component {
  @service adminFeaturesFavorites;
  @service adminFeaturesHistory;
  @service commandCenter;
  @service currentUser;
  @service router;

  @tracked pagesLoaded = false;

  @tracked versionCheck = null;

  recentUrl = getURL("/admin/history");
  featuresUrl = getURL("/admin/features");

  constructor() {
    super(...arguments);
    this.loadCards();
    this.loadVersion();
  }

  @cached
  get recent() {
    return recentOnHome({
      user: this.currentUser,
      visits: this.adminFeaturesHistory.visits,
      favorites: this.adminFeaturesFavorites,
      router: this.router,
    });
  }

  get explore() {
    return explorePages({
      user: this.currentUser,
      known: [...this.recent, ...this.adminFeaturesFavorites.pages],
      router: this.router,
    }).slice(0, EXPLORE_LIMIT);
  }

  // Always last in Explore.
  get standingCards() {
    const whatsNew = updatesCard(
      this.currentUser,
      "what-s-new",
      "whats_new",
      "gift"
    );
    if (whatsNew && this.updateStatus) {
      whatsNew.meta = this.updateStatus.message;
    }
    const hostedSupport = findAdminIaFeature("support", this.currentUser);
    return [
      whatsNew,
      updatesCard(
        this.currentUser,
        "upcoming-changes",
        "upcoming_changes",
        "flask"
      ),
      {
        // Hosting can give Support tabs; otherwise point at community support.
        url: hostedSupport ? "/admin/features/support" : COMMUNITY_SUPPORT_URL,
        external: !hostedSupport,
        title: i18n(homeKey("support")),
        description: i18n(
          homeKey(hostedSupport ? "support_hosted" : "support_community")
        ),
        icon: "circle-question",
      },
    ].filter(Boolean);
  }

  get updateStatus() {
    return this.versionCheck && versionStatus(this.versionCheck);
  }

  @action
  openSearch() {
    this.commandCenter.open({ scope: "admin" });
  }

  // Each section waits for what's above it, so no card moves as you reach for
  // it.
  async loadCards() {
    // Without its history there's no Recent; Recent activity says why it can't
    // load. Favorites say so themselves.
    await Promise.allSettled([
      this.adminFeaturesHistory.load(),
      this.adminFeaturesFavorites.load(),
    ]);
    this.pagesLoaded = true;
  }

  // Updates owns the version; Home's What's new card says if it's current.
  async loadVersion() {
    if (!this.currentUser.admin) {
      return;
    }
    try {
      this.versionCheck = new VersionCheck(
        await ajax("/admin/version_check.json")
      );
    } catch {
      // What's new still opens without the version.
    }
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

      <AdminHomeProblems />

      {{#if (and this.pagesLoaded this.recent.length)}}
        <section class="admin-home__group" data-group="recent">
          <h2 class="admin-home__group-title"><a href={{this.recentUrl}}>{{i18n
                "admin.new_navigation.home.recent"
              }}</a></h2>
          <div class="admin-feature-grid">
            {{#each this.recent as |page|}}
              <AdminFeatureTile @page={{page}} />
            {{/each}}
          </div>
        </section>
      {{/if}}

      {{#if this.pagesLoaded}}
        <section class="admin-home__group" data-group="explore">
          <h2 class="admin-home__group-title"><a
              href={{this.featuresUrl}}
            >{{i18n "admin.new_navigation.home.explore"}}</a></h2>
          <div class="admin-feature-grid">
            {{#each this.explore as |page|}}
              <AdminFeatureTile @page={{page}} />
            {{/each}}
            {{#each this.standingCards as |page|}}
              <AdminFeatureTile @page={{page}} />
            {{/each}}
          </div>
        </section>
      {{/if}}
    </div>
  </template>
}
