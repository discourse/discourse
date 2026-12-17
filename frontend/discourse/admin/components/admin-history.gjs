import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { service } from "@ember/service";
import AdminFeatureTile from "discourse/admin/components/admin-feature-tile";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";

// Spike: this admin's visited admin pages, newest first, grouped by day.
export function groupByDay(visits, filter = "") {
  const term = filter.trim().toLowerCase();
  const groups = new Map();
  for (const visit of [...visits].reverse()) {
    if (term && !visit.title.toLowerCase().includes(term)) {
      continue;
    }
    const day = new Date(visit.at).toLocaleDateString(undefined, {
      weekday: "long",
      month: "long",
      day: "numeric",
    });
    groups.set(day, [...(groups.get(day) ?? []), visit]);
  }
  return [...groups].map(([day, pages]) => ({ day, pages }));
}

export default class AdminHistory extends Component {
  @service adminFeaturesHistory;

  @tracked filter = "";

  updateFilter = (event) => (this.filter = event.target.value);

  clear = () => this.adminFeaturesHistory.clear();

  get days() {
    return groupByDay(this.adminFeaturesHistory.visits, this.filter);
  }

  <template>
    <div class="admin-history">
      <div class="admin-history__controls">
        <input
          class="admin-history__filter"
          placeholder={{i18n "admin.new_navigation.history.filter_placeholder"}}
          type="search"
          value={{this.filter}}
          {{on "input" this.updateFilter}}
        />
        <DButton
          class="btn-default admin-history__clear"
          @action={{this.clear}}
          @icon="trash-can"
          @label="admin.new_navigation.history.clear"
        />
      </div>
      {{#each this.days as |group|}}
        <section class="admin-history__day">
          <h2 class="admin-history__day-title">{{group.day}}</h2>
          {{#each group.pages as |page|}}
            <AdminFeatureTile @page={{page}} />
          {{/each}}
        </section>
      {{else}}
        <p class="admin-history__empty">{{i18n
            "admin.new_navigation.history.empty"
          }}</p>
      {{/each}}
    </div>
  </template>
}
