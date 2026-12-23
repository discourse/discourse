import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { service } from "@ember/service";
import AdminFeatureTile from "discourse/admin/components/admin-feature-tile";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import { recentPages } from "discourse/lib/admin-features-pages";
import { relativeAge } from "discourse/lib/formatter";
import DButton from "discourse/ui-kit/d-button";
import DEmptyState from "discourse/ui-kit/d-empty-state";
import DFilterInput from "discourse/ui-kit/d-filter-input";
import { i18n } from "discourse-i18n";

const PAGE_LIMIT = 24;
const HOME_LIMIT = 6;

// Spike: the admin pages this admin uses most over the last 30 days, ranked
// by frequency, decaying with age, with each page's visit count and last
// visit.
export function historyPages(visits, filter = "", now = Date.now()) {
  const term = filter.trim().toLowerCase();
  const matching = term
    ? visits.filter((visit) => visit.title.toLowerCase().includes(term))
    : visits;

  return recentPages(matching, {
    now,
    days: 30,
    limit: PAGE_LIMIT,
    exclude: ["/admin/history"],
  }).map((page) => ({
    ...page,
    meta: i18n("admin.new_navigation.history.page_meta", {
      count: page.count,
      last: relativeAge(new Date(page.lastAt), {
        format: "medium-with-ago",
        wrapInSpan: false,
      }),
    }),
  }));
}

// The pages in Home's Recent: the first six, without Home itself.
export function recentOnHome(visits) {
  return historyPages(visits.filter(({ url }) => url !== "/admin")).slice(
    0,
    HOME_LIMIT
  );
}

export default class AdminHistory extends Component {
  @service adminFeaturesHistory;

  @tracked filter = "";

  updateFilter = (event) => (this.filter = event.target.value);

  clearFilter = () => (this.filter = "");

  load = () => this.adminFeaturesHistory.load();

  clear = () => this.adminFeaturesHistory.clear();

  get pages() {
    return historyPages(this.adminFeaturesHistory.visits, this.filter);
  }

  get emptyTitle() {
    return this.filter.trim() && this.adminFeaturesHistory.visits.length
      ? i18n("admin.new_navigation.history.no_match")
      : i18n("admin.new_navigation.history.empty");
  }

  <template>
    <div class="admin-history">
      <AdminLoadedContent
        @load={{this.load}}
        @loaded={{this.adminFeaturesHistory.loaded}}
      >
        <div class="admin-history__controls">
          <DFilterInput
            class="admin-history__filter"
            placeholder={{i18n
              "admin.new_navigation.history.filter_placeholder"
            }}
            @containerClass="admin-nav-filter"
            @filterAction={{this.updateFilter}}
            @icons={{hash left="magnifying-glass"}}
            @onClearInput={{this.clearFilter}}
            @value={{this.filter}}
          />
          <DButton
            class="btn-default admin-history__clear"
            @action={{this.clear}}
            @icon="trash-can"
            @label="admin.new_navigation.history.clear"
          />
        </div>
        {{#if this.pages.length}}
          <div class="admin-history__pages">
            {{#each this.pages as |page|}}
              <AdminFeatureTile @page={{page}} />
            {{/each}}
          </div>
        {{else}}
          <DEmptyState
            class="admin-history__empty"
            @icon="clock-rotate-left"
            @identifier="admin-history-empty"
            @title={{this.emptyTitle}}
          />
        {{/if}}
      </AdminLoadedContent>
    </div>
  </template>
}
