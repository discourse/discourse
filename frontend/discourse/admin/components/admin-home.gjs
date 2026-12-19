import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import AdminFeatureTile from "discourse/admin/components/admin-feature-tile";
import { explorePages } from "discourse/admin/lib/admin-ia-explore";
import { adminIaSections } from "discourse/admin/lib/admin-ia-registry";
import { loadSettingChanges } from "discourse/admin/lib/admin-setting-changes";
import VersionCheck from "discourse/admin/models/version-check";
import PluginOutlet from "discourse/components/plugin-outlet";
import lazyHash from "discourse/helpers/lazy-hash";
import { ajax } from "discourse/lib/ajax";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import dFormatDate from "discourse/ui-kit/helpers/d-format-date";
import { i18n } from "discourse-i18n";

const COMMUNITY_SUPPORT_URL = "https://meta.discourse.org";
const WIDGET_LIMIT = 5;

// Spike: new features the admin hasn't opened yet.
export function exploreSuggestions(visitedUrls, limit = 3) {
  return adminIaSections()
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

// Registry items without tabs aren't listed, so this is null for them.
function featureUrl(itemId) {
  const section = adminIaSections().find((s) =>
    s.items.some((item) => item.id === itemId && !item.shortcut)
  );
  return section ? getURL(`/admin/features/${section.id}/${itemId}`) : null;
}

const releasedAt = (feature) => feature.released_at || feature.created_at;

export default class AdminHome extends Component {
  @service adminFeaturesHistory;
  @service commandCenter;
  @service currentUser;

  @tracked changes = [];
  @tracked newFeatures = [];
  @tracked suggestions = [];
  @tracked versionCheck = null;

  recentChangesUrl = getURL("/admin/recent-changes");
  updatesUrl = featureUrl("updates");
  // Hosting can give Support tabs; otherwise point at community support.
  supportUrl = featureUrl("support");

  constructor() {
    super(...arguments);
    this.loadSuggestions();
    this.loadChanges();
    this.loadNewFeatures();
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
      ...exploreSuggestions(visited),
    ].slice(0, 4);
  }

  @action
  openSearch() {
    this.commandCenter.open({ scope: "admin" });
  }

  async loadSuggestions() {
    try {
      const result = await ajax("/admin/features/explore.json");
      this.suggestions = result.suggestions;
      this.versionCheck = result.version
        ? new VersionCheck(result.version)
        : null;
    } catch {
      // Explore still shows new features without the suggestions.
    }
  }

  async loadChanges() {
    try {
      this.changes = await loadSettingChanges({ limit: WIDGET_LIMIT });
    } catch {
      // The widget says there's nothing to show; the page still works.
    }
  }

  async loadNewFeatures() {
    try {
      const result = await ajax("/admin/whats-new.json");
      this.newFeatures = [...(result.new_features ?? [])]
        .sort((a, b) => new Date(releasedAt(b)) - new Date(releasedAt(a)))
        .slice(0, WIDGET_LIMIT);
    } catch {
      // The widget says there's nothing to show; the page still works.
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
                <li class="admin-home__list-item" data-change-id={{change.id}}>
                  <span class="admin-home__list-title" title={{change.subject}}>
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
