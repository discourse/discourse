import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminFeatureDashboard from "discourse/admin/components/admin-feature-dashboard";
import AdminHomeShortcuts, {
  homeShortcutUrls,
} from "discourse/admin/components/admin-home-shortcuts";
import { recentOnHome } from "discourse/admin/lib/admin-ia-recent";
import { relativeAge } from "discourse/lib/formatter";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import DShortcut from "discourse/ui-kit/d-shortcut";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

const FAVORITES_LIMIT = 3;
const PROBLEMS_LIMIT = 3;

// Problems are written as HTML, with links; a line is one link of its own.
const plainText = (html) =>
  new DOMParser().parseFromString(html, "text/html").body.textContent.trim();

const age = (at) =>
  relativeAge(new Date(at), { format: "medium-with-ago", wrapInSpan: false });

// "{Feature} › {tab}", with the feature standing out.
const PageTitle = <template>
  {{#let (splitTitle @title) as |title|}}
    <span class="admin-home__page-title"><strong
      >{{title.feature}}</strong>{{title.rest}}</span>
  {{/let}}
</template>;

function splitTitle(title) {
  const end = title.indexOf(" › ");
  return end < 0
    ? { feature: title }
    : { feature: title.slice(0, end), rest: title.slice(end) };
}

// Spike: the admin Home: search, shortcuts, the first favorites beside the
// problems that need attention and the latest visits, then the dashboard (PM
// post 409).
export default class AdminHome extends Component {
  @service adminFeaturesFavorites;
  @service adminFeaturesHistory;
  @service commandCenter;
  @service currentUser;
  @service router;

  @tracked pagesLoaded = false;
  @tracked allProblems = [];

  recentUrl = getURL("/admin/history");
  problemsUrl = getURL("/admin/features/problem-checks/problems");

  #dashboard = Promise.withResolvers();

  constructor() {
    super(...arguments);
    this.loadPages();
  }

  get favorites() {
    return this.adminFeaturesFavorites.pages.slice(0, FAVORITES_LIMIT);
  }

  @cached
  get recent() {
    return recentOnHome({
      user: this.currentUser,
      visits: this.adminFeaturesHistory.visits,
      favorites: this.adminFeaturesFavorites,
      linked: homeShortcutUrls(this.currentUser),
      router: this.router,
    });
  }

  get problems() {
    const shown = this.allProblems
      .toSorted((a, b) => a.priority.localeCompare(b.priority) || a.id - b.id)
      .slice(0, PROBLEMS_LIMIT);
    return shown.map(({ id, priority, message }) => ({
      id,
      high: priority === "high",
      text: plainText(message),
    }));
  }

  get moreProblems() {
    return Math.max(this.allProblems.length - PROBLEMS_LIMIT, 0);
  }

  @action
  openSearch() {
    this.commandCenter.open({ scope: "admin" });
  }

  // The dashboard's request has the stored problems too. Without it there are
  // none here, and the dashboard says it can't load.
  @action
  dashboardFetched(dashboard) {
    this.allProblems = dashboard?.problems ?? [];
    this.#dashboard.resolve();
  }

  // Everything shows at once, so nothing moves as you reach for it. Without
  // its history there are no visits; Recent activity says why it can't load.
  // Favorites say so themselves.
  async loadPages() {
    await Promise.allSettled([
      this.adminFeaturesHistory.load(),
      this.adminFeaturesFavorites.load(),
      this.#dashboard.promise,
    ]);
    this.pagesLoaded = true;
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

      <AdminHomeShortcuts />

      {{#if this.pagesLoaded}}
        <div class="admin-home__pages">
          {{#if this.favorites.length}}
            <section class="admin-home__group" data-group="favorites">
              <h2 class="admin-home__group-title">{{i18n
                  "admin.new_navigation.home.favorites"
                }}</h2>
              <ul class="admin-home__favorites">
                {{#each this.favorites key="url" as |page|}}
                  <li>
                    <a class="admin-home__favorite" href={{getURL page.url}}>
                      {{dIcon page.icon}}
                      <PageTitle @title={{page.title}} />
                    </a>
                  </li>
                {{/each}}
              </ul>
            </section>
          {{/if}}

          {{#if (or this.problems.length this.recent.length)}}
            <section class="admin-home__group" data-group="recent">
              <div class="admin-home__group-header">
                <h2 class="admin-home__group-title">{{i18n
                    "admin.new_navigation.home.recent"
                  }}</h2>
                <a href={{this.recentUrl}}>{{i18n
                    "admin.new_navigation.home.show_all"
                  }}</a>
              </div>
              <ul class="admin-home__lines">
                {{#each this.problems key="id" as |problem|}}
                  <li>
                    <a
                      class="admin-home__line --problem
                        {{if problem.high '--high'}}"
                      href={{this.problemsUrl}}
                    >
                      {{dIcon "triangle-exclamation"}}
                      <span
                        class="admin-home__problem"
                        title={{problem.text}}
                      >{{problem.text}}</span>
                    </a>
                  </li>
                {{/each}}
                {{#if this.moreProblems}}
                  <li>
                    <a
                      class="admin-home__line --more"
                      href={{this.problemsUrl}}
                    >{{i18n
                        "admin.new_navigation.home.more_problems"
                        count=this.moreProblems
                      }}</a>
                  </li>
                {{/if}}
                {{#each this.recent key="url" as |page|}}
                  <li>
                    <a class="admin-home__line --page" href={{getURL page.url}}>
                      <PageTitle @title={{page.title}} />
                      <span
                        class="admin-home__page-description"
                      >{{page.description}}</span>
                      <span class="admin-home__page-age">{{age
                          page.lastAt
                        }}</span>
                    </a>
                  </li>
                {{/each}}
              </ul>
            </section>
          {{/if}}
        </div>
      {{/if}}

      <section class="admin-home__dashboard" hidden={{not this.pagesLoaded}}>
        <AdminFeatureDashboard
          @onChangeQueryParams={{@onChangeQueryParams}}
          @onFetched={{this.dashboardFetched}}
          @queryParams={{@queryParams}}
          @showTitle={{true}}
        />
      </section>
    </div>
  </template>
}
