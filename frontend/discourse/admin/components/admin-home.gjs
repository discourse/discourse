import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminFeatureTile from "discourse/admin/components/admin-feature-tile";
import { explorePages } from "discourse/admin/lib/admin-ia-explore";
import { adminIaSections } from "discourse/admin/lib/admin-ia-registry";
import VersionCheck from "discourse/admin/models/version-check";
import PluginOutlet from "discourse/components/plugin-outlet";
import lazyHash from "discourse/helpers/lazy-hash";
import { recentPages } from "discourse/lib/admin-features-pages";
import { ajax } from "discourse/lib/ajax";
import { relativeAge } from "discourse/lib/formatter";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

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

export default class AdminHome extends Component {
  @service adminFeaturesHistory;
  @service commandCenter;
  @service currentUser;

  @tracked health = null;
  @tracked suggestions = [];
  @tracked versionCheck = null;

  constructor() {
    super(...arguments);
    this.loadSuggestions();
  }

  get greeting() {
    const hour = new Date().getHours();
    const part = hour < 12 ? "morning" : hour < 18 ? "afternoon" : "evening";
    return i18n(`admin.new_navigation.home.greeting_${part}`, {
      name: this.currentUser.name || this.currentUser.username,
    });
  }

  // Up to two rows of three.
  get recent() {
    return recentPages(this.adminFeaturesHistory.visits, {
      exclude: ["/admin", "/admin/history"],
      limit: 6,
    }).map((page) => ({
      ...page,
      meta: relativeAge(new Date(page.lastAt), {
        format: "medium-with-ago",
        wrapInSpan: false,
      }),
    }));
  }

  get healthItems() {
    const { problems = 0, review = 0 } = this.health ?? {};
    return [
      problems && {
        id: "problems",
        url: "/admin/features/advanced/problem-checks",
        icon: "triangle-exclamation",
        label: i18n("admin.new_navigation.home.problems", { count: problems }),
      },
      review && {
        id: "review",
        url: "/review",
        icon: "flag",
        label: i18n("admin.new_navigation.home.review", { count: review }),
      },
    ].filter(Boolean);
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
      this.health = result.health;
      this.versionCheck = result.version
        ? new VersionCheck(result.version)
        : null;
    } catch {
      // Explore still shows new features without the suggestions.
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

      {{#if this.versionCheck}}
        <PluginOutlet
          @name="admin-upgrade-header"
          @outletArgs={{lazyHash versionCheck=this.versionCheck}}
        />
      {{/if}}

      {{#if this.healthItems.length}}
        <ul
          aria-label={{i18n "admin.new_navigation.home.health_label"}}
          class="admin-home__health"
        >
          {{#each this.healthItems as |item|}}
            <li>
              <a
                class="admin-home__health-item"
                data-health={{item.id}}
                href={{getURL item.url}}
              >{{dIcon item.icon}} {{item.label}}</a>
            </li>
          {{/each}}
        </ul>
      {{/if}}

      {{#each
        (array
          (hash
            id="recent"
            title=(i18n "admin.new_navigation.home.recent")
            pages=this.recent
          )
          (hash
            id="explore"
            title=(i18n "admin.new_navigation.home.explore")
            pages=this.explore
          )
        )
        as |group|
      }}
        {{#if group.pages.length}}
          <section class="admin-home__group" data-group={{group.id}}>
            <h2 class="admin-home__group-title">{{group.title}}</h2>
            <div class="admin-home__tiles">
              {{#each group.pages as |page|}}
                <AdminFeatureTile @page={{page}} />
              {{/each}}
            </div>
          </section>
        {{/if}}
      {{/each}}
    </div>
  </template>
}
