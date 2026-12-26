import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminFeatureTile from "discourse/admin/components/admin-feature-tile";
import { explorePages } from "discourse/admin/lib/admin-ia-explore";
import { featurePath } from "discourse/admin/lib/admin-ia-feature-route";
import { recentOnHome } from "discourse/admin/lib/admin-ia-recent";
import { visibleAdminIaSections } from "discourse/admin/lib/admin-ia-registry";
import { versionStatus } from "discourse/admin/lib/version-status";
import AdminDashboard from "discourse/admin/models/admin-dashboard";
import VersionCheck from "discourse/admin/models/version-check";
import { ajax } from "discourse/lib/ajax";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import DShortcut from "discourse/ui-kit/d-shortcut";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

const COMMUNITY_SUPPORT_URL = "https://meta.discourse.org";

const EXPLORE_LIMIT = 3;

const WHATS_NEW_TAB = "what-s-new";

const homeKey = (name) => `admin.new_navigation.home.${name}`;

// The feature with the tabs this staff member can use, if any.
function visibleFeature(user, itemId) {
  return visibleAdminIaSections(user)
    .flatMap((section) => section.items)
    .find((item) => item.id === itemId && !item.shortcut);
}

// A card for one of Updates' tabs (What's new, Upcoming changes), if this
// staff member can open it.
function updatesCard(user, tabId, key, icon) {
  const item = visibleFeature(user, "updates");
  if (!item?.tabs.some((tab) => tab.id === tabId)) {
    return;
  }
  return {
    url: featurePath("updates", tabId),
    title: i18n(homeKey(`${key}.title`)),
    description: i18n(homeKey(`${key}.description`)),
    icon,
  };
}

// The admin Home: search, problems that need attention, the pages used most
// lately, then three features to explore this week with what's new, upcoming
// changes and support after them.
export default class AdminHome extends Component {
  @service adminFeaturesFavorites;
  @service adminFeaturesHistory;
  @service adminNavManager;
  @service adminSidebarStateManager;
  @service commandCenter;
  @service currentUser;
  @service router;

  @tracked pagesLoaded = false;

  @tracked problemCount = 0;

  @tracked versionCheck = null;

  recentUrl = getURL("/admin/history");
  featuresUrl = getURL("/admin/features");
  problemsUrl = getURL(featurePath("problem-checks", "problems"));

  constructor() {
    super(...arguments);
    this.#loadCards();
    this.#loadVersion();
  }

  @cached
  get recent() {
    return recentOnHome({
      adminFeaturesFavorites: this.adminFeaturesFavorites,
      currentUser: this.currentUser,
      linked: this.standingPages
        .filter((page) => !page.external)
        .map((page) => page.url),
      root: this.adminNavManager.filteredNavMap.find(
        (section) => section.name === "root"
      ),
      router: this.router,
      visits: this.adminFeaturesHistory.visits,
    });
  }

  get explore() {
    return explorePages({
      user: this.currentUser,
      known: [...this.recent, ...this.adminFeaturesFavorites.pages],
      router: this.router,
    }).slice(0, EXPLORE_LIMIT);
  }

  // Always last in Explore, so never in Recent.
  @cached
  get standingPages() {
    const hostedSupport = visibleFeature(this.currentUser, "support");
    return [
      updatesCard(this.currentUser, WHATS_NEW_TAB, "whats_new", "gift"),
      updatesCard(
        this.currentUser,
        "upcoming-changes",
        "upcoming_changes",
        "flask"
      ),
      {
        // Hosting can give Support tabs; otherwise point at community support.
        url: hostedSupport ? featurePath("support") : COMMUNITY_SUPPORT_URL,
        external: !hostedSupport,
        title: i18n(homeKey("support")),
        description: i18n(
          homeKey(hostedSupport ? "support_hosted" : "support_community")
        ),
        icon: "circle-question",
      },
    ].filter(Boolean);
  }

  // Apart from the pages, so Recent stays put when the version loads.
  get standingCards() {
    const status = this.updateStatus;
    const meta = status?.failed ? null : status?.message;
    const whatsNewUrl = featurePath("updates", WHATS_NEW_TAB);
    return this.standingPages.map((page) =>
      meta && page.url === whatsNewUrl ? { ...page, meta } : page
    );
  }

  get updateStatus() {
    return this.versionCheck && versionStatus(this.versionCheck);
  }

  // Actions run from the command center.
  get searchLabel() {
    return this.commandCenter.enabled
      ? homeKey("search")
      : "admin.search.instructions";
  }

  @action
  openSearch() {
    this.adminSidebarStateManager.toggleSearch();
  }

  // Each section waits for what's above it, so no card moves as you reach for
  // it.
  async #loadCards() {
    // Without its history there's no Recent; Recent activity says why it can't
    // load. Favorites say so themselves.
    await Promise.allSettled([
      this.adminFeaturesHistory.load(),
      this.adminFeaturesFavorites.load(),
      this.#loadProblemCount(),
    ]);
    this.pagesLoaded = true;
  }

  // The stored problems, without running the checks. Problem checks says why
  // they can't load.
  async #loadProblemCount() {
    this.problemCount = (await AdminDashboard.fetch()).problems?.length ?? 0;
  }

  // Updates owns the version; Home's What's new card says if it's current.
  async #loadVersion() {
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
      {{#if this.adminSidebarStateManager.canSearch}}
        <DShortcut @keys="mod+k" as |shortcut|>
          <DButton
            aria-keyshortcuts={{shortcut.aria}}
            class="admin-home__search"
            @action={{this.openSearch}}
            @icon="magnifying-glass"
            @label={{this.searchLabel}}
          >
            <shortcut.Kbd />
          </DButton>
        </DShortcut>
      {{/if}}

      {{#if (and this.pagesLoaded this.problemCount)}}
        <a class="admin-home__problems" href={{this.problemsUrl}}>
          {{dIcon "triangle-exclamation"}}
          {{i18n "admin.new_navigation.home.problems" count=this.problemCount}}
        </a>
      {{/if}}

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
