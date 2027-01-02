import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import AdminConfigAreaEmptyList from "discourse/admin/components/admin-config-area-empty-list";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import DashboardSiteAdvice from "discourse/admin/components/dashboard/site-advice";
import AdminDashboard from "discourse/admin/models/admin-dashboard";
import { ajax } from "discourse/lib/ajax";

// Spike: Problem checks › Problems lists what needs attention now
// (it was on the dashboard). Checks' configuration is the next tab.
export default class AdminFeatureProblems extends Component {
  @tracked problems = null;

  // The checks run every few minutes; only refreshing runs them again.
  @action
  async load() {
    const { problems } = await (this.problems
      ? AdminDashboard.fetchProblems()
      : AdminDashboard.fetch());
    this.problems = problems ?? [];
  }

  @action
  async ignore(problem) {
    await ajax(`/admin/admin_notices/${problem.id}`, { type: "DELETE" });
    this.problems = this.problems.filter(
      (candidate) => candidate.id !== problem.id
    );
  }

  <template>
    <AdminLoadedContent
      @load={{this.load}}
      @loaded={{this.problems}}
      as |reload|
    >
      {{#if this.problems.length}}
        <DashboardSiteAdvice
          @onIgnore={{this.ignore}}
          @onRefresh={{reload}}
          @problems={{this.problems}}
        />
      {{else}}
        <AdminConfigAreaEmptyList
          @ctaAction={{reload}}
          @ctaLabel="admin.dashboard.refresh_problems"
          @emptyLabel="admin.new_navigation.problems.empty"
        />
      {{/if}}
    </AdminLoadedContent>
  </template>
}
