import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import AdminFeatureTile from "discourse/admin/components/admin-feature-tile";
import { historyPages } from "discourse/admin/components/admin-history";
import { explorePages } from "discourse/admin/lib/admin-ia-explore";
import { visibleAdminIaSections } from "discourse/admin/lib/admin-ia-registry";
import { loadSettingChanges } from "discourse/admin/lib/admin-setting-changes";
import { versionStatus } from "discourse/admin/lib/version-status";
import VersionCheck from "discourse/admin/models/version-check";
import PluginOutlet from "discourse/components/plugin-outlet";
import lazyHash from "discourse/helpers/lazy-hash";
import { ajax } from "discourse/lib/ajax";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dFormatDate from "discourse/ui-kit/helpers/d-format-date";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

const COMMUNITY_SUPPORT_URL = "https://meta.discourse.org";
const UPDATES_LIMIT = 5;
const CHANGES_LIMIT = 5;
const RECENT_LIMIT = 6;
const EXPLORE_LIMIT = 4;

/**
 * New features this staff member can use and hasn't opened yet.
 *
 * @param {object} user
 * @param {Set<string>} visitedUrls
 * @param {number} [limit]
 */
export function exploreSuggestions(user, visitedUrls, limit = 3) {
  return visibleAdminIaSections(user)
    .flatMap((section) =>
      section.items
        .filter((item) => item.isNew && !item.shortcut)
        .map((item) => ({
          url: `/admin/features/${section.id}/${item.id}`,
          title: item.name,
          icon: item.icon,
          description: item.description,
        }))
    )
    .filter((page) => !visitedUrls.has(page.url))
    .slice(0, limit);
}

// Null for registry items without tabs this staff member can use.
function featureUrl(user, itemId) {
  const section = visibleAdminIaSections(user).find((s) =>
    s.items.some((item) => item.id === itemId && !item.shortcut)
  );
  return section ? getURL(`/admin/features/${section.id}/${itemId}`) : null;
}

const releasedAt = (feature) => feature.released_at || feature.created_at;

export default class AdminHome extends Component {
  @service adminFeaturesHistory;
  @service adminSidebarStateManager;
  @service commandCenter;
  @service currentUser;
  @service modal;

  @tracked changes = [];
  @tracked newFeatures = [];
  @tracked suggestions = [];
  @tracked versionCheck = null;

  historyUrl = getURL("/admin/history");
  recentChangesUrl = getURL("/admin/recent-changes");
  updatesUrl = featureUrl(this.currentUser, "updates");
  // Hosting can give Support tabs; otherwise point at community support.
  supportUrl = featureUrl(this.currentUser, "support");

  constructor() {
    super(...arguments);
    this.adminFeaturesHistory.load();
    this.#loadSuggestions();
    if (this.showsChanges) {
      this.#loadChanges();
    }
    this.#loadNewFeatures();
    this.#loadVersion();
  }

  // Only admins see setting changes in the staff action log.
  get showsChanges() {
    return this.currentUser.admin;
  }

  get recent() {
    return historyPages(this.adminFeaturesHistory.visits)
      .filter((page) => page.url !== "/admin")
      .slice(0, RECENT_LIMIT);
  }

  get greeting() {
    const hour = new Date().getHours();
    const part = hour < 12 ? "morning" : hour < 18 ? "afternoon" : "evening";
    return i18n(`admin.new_navigation.home.greeting_${part}`, {
      name: this.currentUser.name || this.currentUser.username,
    });
  }

  get explore() {
    const visited = new Set(this.adminFeaturesHistory.visits.map((v) => v.url));
    return [
      ...explorePages(this.suggestions),
      ...exploreSuggestions(this.currentUser, visited),
    ].slice(0, EXPLORE_LIMIT);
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

  async #loadSuggestions() {
    try {
      const result = await ajax("/admin/features/explore.json");
      this.suggestions = result.suggestions;
    } catch {
      // Explore still shows new features without the suggestions.
    }
  }

  async #loadVersion() {
    try {
      this.versionCheck = new VersionCheck(
        await ajax("/admin/version_check.json")
      );
    } catch {
      // Updates still lists What's new.
    }
  }

  async #loadChanges() {
    try {
      this.changes = await loadSettingChanges({ limit: CHANGES_LIMIT });
    } catch {
      // Recent changes says there's nothing to show; the page still works.
    }
  }

  async #loadNewFeatures() {
    try {
      const result = await ajax("/admin/whats-new.json");
      this.newFeatures = [...(result.new_features ?? [])]
        .sort((a, b) => new Date(releasedAt(b)) - new Date(releasedAt(a)))
        .slice(0, UPDATES_LIMIT);
    } catch {
      // Updates says there's nothing to show; the page still works.
    }
  }

  <template>
    <div class="admin-home">
      <h1 class="admin-home__greeting">{{this.greeting}}</h1>
      <DButton
        class="admin-home__search"
        @action={{this.openSearch}}
        @icon="magnifying-glass"
        @label="admin.new_navigation.home.search"
      />

      {{#if this.recent.length}}
        <section class="admin-home__group" data-group="recent">
          <div class="admin-home__group-header">
            <h2 class="admin-home__group-title">{{i18n
                "admin.new_navigation.home.recent"
              }}</h2>
            <a class="admin-home__view-all" href={{this.historyUrl}}>{{i18n
                "admin.new_navigation.home.view_all"
              }}</a>
          </div>
          <div class="admin-home__tiles">
            {{#each this.recent as |page|}}
              <AdminFeatureTile @page={{page}} />
            {{/each}}
          </div>
        </section>
      {{/if}}

      {{#if this.explore.length}}
        <section class="admin-home__group" data-group="explore">
          <h2 class="admin-home__group-title">{{i18n
              "admin.new_navigation.home.explore"
            }}</h2>
          <div class="admin-home__tiles">
            {{#each this.explore as |page|}}
              <AdminFeatureTile @page={{page}} />
            {{/each}}
          </div>
        </section>
      {{/if}}

      <div class="admin-home__widgets">
        {{#if this.showsChanges}}
          <AdminConfigAreaCard
            class="admin-home__recent-changes"
            @heading="admin.new_navigation.home.recent_changes"
          >
            <:headerAction>
              <a
                class="admin-home__view-all"
                href={{this.recentChangesUrl}}
              >{{i18n "admin.new_navigation.home.view_all"}}</a>
            </:headerAction>
            <:content>
              <ul class="admin-home__list">
                {{#each this.changes as |change|}}
                  <li
                    class="admin-home__list-item"
                    data-change-id={{change.id}}
                  >
                    <span
                      class="admin-home__list-title"
                      title={{change.subject}}
                    >
                      {{change.settingName}}
                      <ins
                        class="admin-home__change-value"
                      >{{change.new_value}}</ins>
                    </span>
                    <span class="admin-home__list-meta">
                      {{#if change.settingPlace}}
                        {{change.settingPlace}}
                        ·
                      {{/if}}
                      {{change.acting_user.username}}
                      {{dFormatDate change.created_at leaveAgo="true"}}
                    </span>
                  </li>
                {{else}}
                  <li class="admin-home__list-empty">{{i18n
                      "admin.new_navigation.home.recent_changes_empty"
                    }}</li>
                {{/each}}
              </ul>
            </:content>
          </AdminConfigAreaCard>
        {{/if}}

        <AdminConfigAreaCard
          class="admin-home__updates"
          @heading="admin.new_navigation.home.updates"
        >
          <:headerAction>
            {{#if this.updatesUrl}}
              <a class="admin-home__view-all" href={{this.updatesUrl}}>{{i18n
                  "admin.new_navigation.home.view_all"
                }}</a>
            {{/if}}
          </:headerAction>
          <:content>
            {{#if this.updateStatus}}
              <div
                class={{dConcatClass
                  "admin-home__version"
                  this.updateStatus.className
                }}
              >
                {{dIcon this.updateStatus.icon}}
                {{this.updateStatus.message}}
              </div>
            {{/if}}
            {{#if this.versionCheck}}
              <PluginOutlet
                @name="admin-upgrade-header"
                @outletArgs={{lazyHash versionCheck=this.versionCheck}}
              />
            {{/if}}
            <ul class="admin-home__list">
              {{#each this.newFeatures as |feature|}}
                <li class="admin-home__list-item">
                  <span class="admin-home__list-title">{{feature.title}}</span>
                  <span class="admin-home__list-meta">{{dFormatDate
                      (releasedAt feature)
                      leaveAgo="true"
                    }}</span>
                </li>
              {{else}}
                <li class="admin-home__list-empty">{{i18n
                    "admin.new_navigation.home.updates_empty"
                  }}</li>
              {{/each}}
            </ul>
          </:content>
        </AdminConfigAreaCard>

        <AdminConfigAreaCard
          class="admin-home__support"
          @heading="admin.new_navigation.home.support"
        >
          <:content>
            {{#if this.supportUrl}}
              <a
                class="admin-home__support-link"
                href={{this.supportUrl}}
              >{{i18n "admin.new_navigation.home.support_hosted"}}</a>
            {{else}}
              <a
                class="admin-home__support-link"
                href={{COMMUNITY_SUPPORT_URL}}
                rel="noopener noreferrer"
                target="_blank"
              >{{i18n "admin.new_navigation.home.support_community"}}</a>
            {{/if}}
          </:content>
        </AdminConfigAreaCard>
      </div>
    </div>
  </template>
}
