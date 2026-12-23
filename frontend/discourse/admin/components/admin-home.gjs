import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminFeatureTile from "discourse/admin/components/admin-feature-tile";
import { historyPages } from "discourse/admin/components/admin-history";
import AdminHomeProblems from "discourse/admin/components/admin-home-problems";
import {
  exploreList,
  loadExploreSuggestions,
} from "discourse/admin/lib/admin-ia-explore";
import { featurePath } from "discourse/admin/lib/admin-ia-feature-route";
import { visibleAdminIaSections } from "discourse/admin/lib/admin-ia-registry";
import { versionStatus } from "discourse/admin/lib/version-status";
import VersionCheck from "discourse/admin/models/version-check";
import { ajax } from "discourse/lib/ajax";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";

const COMMUNITY_SUPPORT_URL = "https://meta.discourse.org";

// Two rows of three, and one.
const RECENT_LIMIT = 6;
const EXPLORE_LIMIT = 3;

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

// The admin Home: search, problems that need attention, the pages used
// most lately, the first of Explore's suggestions, then the Discourse cards
// (what's new, upcoming changes and support).
export default class AdminHome extends Component {
  @service adminFeaturesHistory;
  @service adminSidebarStateManager;
  @service commandCenter;
  @service currentUser;
  @service modal;
  @service router;

  @tracked historyLoaded = false;

  @tracked exploreLoaded = false;
  @tracked suggestions = [];

  @tracked versionCheck = null;

  recentUrl = getURL("/admin/history");
  exploreUrl = getURL("/admin/explore");

  constructor() {
    super(...arguments);
    this.#loadCards();
    this.#loadVersion();
  }

  // Recent activity's list, without Home itself.
  get recent() {
    return historyPages(
      this.adminFeaturesHistory.visits.filter(({ url }) => url !== "/admin")
    ).slice(0, RECENT_LIMIT);
  }

  get explore() {
    return exploreList(this.suggestions, {
      user: this.currentUser,
      visits: this.adminFeaturesHistory.visits,
      router: this.router,
    }).slice(0, EXPLORE_LIMIT);
  }

  get discourseCards() {
    const whatsNew = updatesCard(
      this.currentUser,
      "what-s-new",
      "whats_new",
      "gift"
    );
    if (whatsNew && this.updateStatus) {
      whatsNew.meta = this.updateStatus.message;
    }
    const hostedSupport = visibleFeature(this.currentUser, "support");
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

  get updateStatus() {
    return this.versionCheck && versionStatus(this.versionCheck);
  }

  @action
  openSearch() {
    if (this.commandCenter.enabled) {
      this.commandCenter.open({ scope: "admin" });
    } else {
      this.modal.show(this.adminSidebarStateManager.modals.adminSearch);
    }
  }

  // Each section waits for what's above it, so no card moves as you reach for
  // it.
  async #loadCards() {
    const suggestions = loadExploreSuggestions();
    await this.adminFeaturesHistory.load();
    this.historyLoaded = true;
    this.suggestions = await suggestions;
    this.exploreLoaded = true;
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
      <DButton
        class="admin-home__search"
        @action={{this.openSearch}}
        @icon="magnifying-glass"
        @label="admin.new_navigation.home.search"
      />

      <AdminHomeProblems />

      {{#if this.historyLoaded}}
        <section class="admin-home__group" data-group="recent">
          <h2 class="admin-home__group-title"><a href={{this.recentUrl}}>{{i18n
                "admin.new_navigation.home.recent"
              }}</a></h2>
          {{#if this.recent.length}}
            <div class="admin-feature-grid">
              {{#each this.recent as |page|}}
                <AdminFeatureTile @page={{page}} />
              {{/each}}
            </div>
          {{else}}
            <p class="admin-home__empty">{{i18n
                "admin.new_navigation.history.empty"
              }}</p>
          {{/if}}
        </section>
      {{/if}}

      {{#if this.exploreLoaded}}
        {{#if this.explore.length}}
          <section class="admin-home__group" data-group="explore">
            <h2 class="admin-home__group-title"><a
                href={{this.exploreUrl}}
              >{{i18n "admin.new_navigation.home.explore"}}</a></h2>
            <div class="admin-feature-grid">
              {{#each this.explore as |page|}}
                <AdminFeatureTile @page={{page}} />
              {{/each}}
            </div>
          </section>
        {{/if}}

        <section class="admin-home__group" data-group="discourse">
          <h2 class="admin-home__group-title">{{i18n
              "admin.new_navigation.home.discourse"
            }}</h2>
          <div class="admin-feature-grid">
            {{#each this.discourseCards as |page|}}
              <AdminFeatureTile @page={{page}} />
            {{/each}}
          </div>
        </section>
      {{/if}}
    </div>
  </template>
}
