import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminFeatureTile from "discourse/admin/components/admin-feature-tile";
import { featureUrl } from "discourse/admin/lib/admin-ia-destination";
import { findAdminIaFeature } from "discourse/admin/lib/admin-ia-registry";
import { versionStatus } from "discourse/admin/lib/version-status";
import VersionCheck from "discourse/admin/models/version-check";
import { ajax } from "discourse/lib/ajax";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import DPageHeader from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";

const COMMUNITY_SUPPORT_URL = "https://meta.discourse.org";

// The features Home's Management cards open, in order (PM 420271 post 223).
export const MANAGEMENT_FEATURES = [
  "review",
  "users",
  "groups",
  "categories",
  "tags",
];

const homeKey = (name) => `admin.new_navigation.home.${name}`;

// A card for a feature this staff member can use, from its registry entry.
function featureCard(user, itemId) {
  const item = findAdminIaFeature(itemId, user)?.item;
  return (
    item && {
      url: featureUrl(item),
      title: item.name,
      icon: item.icon,
      description: item.description,
    }
  );
}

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

// Spike: the admin Home: search, the Management cards, a link to recent
// activity, then the Discourse cards (what's new, upcoming changes, explore
// and support).
export default class AdminHome extends Component {
  @service commandCenter;
  @service currentUser;

  @tracked versionCheck = null;

  recentActivityUrl = getURL("/admin/history");

  constructor() {
    super(...arguments);
    this.loadVersion();
  }

  get greeting() {
    const hour = new Date().getHours();
    const part = hour < 12 ? "morning" : hour < 18 ? "afternoon" : "evening";
    return i18n(homeKey(`greeting_${part}`), {
      name: this.currentUser.name || this.currentUser.username,
    });
  }

  get managementCards() {
    return MANAGEMENT_FEATURES.map((id) =>
      featureCard(this.currentUser, id)
    ).filter(Boolean);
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
        url: "/admin/explore",
        title: i18n(homeKey("explore_card.title")),
        description: i18n(homeKey("explore_card.description")),
        icon: "lightbulb",
      },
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
      <DPageHeader
        class="admin-home__greeting"
        @hideTabs={{true}}
        @titleLabel={{this.greeting}}
      />
      <DButton
        class="admin-home__search"
        @action={{this.openSearch}}
        @icon="magnifying-glass"
        @label="admin.new_navigation.home.search"
      />

      {{#if this.managementCards.length}}
        <section class="admin-home__group" data-group="management">
          <h2 class="admin-home__group-title">{{i18n
              "admin.new_navigation.home.management"
            }}</h2>
          <div class="admin-feature-grid">
            {{#each this.managementCards as |page|}}
              <AdminFeatureTile @page={{page}} />
            {{/each}}
          </div>
        </section>
      {{/if}}

      <a
        class="admin-home__recent-activity"
        href={{this.recentActivityUrl}}
      >{{i18n "admin.new_navigation.home.recent_activity"}}</a>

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
    </div>
  </template>
}
