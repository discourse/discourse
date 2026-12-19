import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import AdminConfigAreaEmptyList from "discourse/admin/components/admin-config-area-empty-list";
import DashboardSiteAdvice from "discourse/admin/components/dashboard/site-advice";
import AdminDashboard from "discourse/admin/models/admin-dashboard";
import { ajax } from "discourse/lib/ajax";
import { extractError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

// Spike: Advanced › Problem checks › Problems lists what needs attention now
// (it was on the dashboard). Checks' configuration is the next tab.
export default class AdminFeatureProblems extends Component {
  @tracked problems = null;
  @tracked loadError = null;

  constructor() {
    super(...arguments);
    this.load();
  }

  @action
  async load() {
    try {
      const { problems } = await AdminDashboard.fetchProblems();
      this.problems = problems ?? [];
      this.loadError = null;
    } catch (error) {
      this.problems ??= [];
      this.loadError = extractError(error);
    }
  }

  @action
  async ignore(problem) {
    await ajax(`/admin/admin_notices/${problem.id}`, { type: "DELETE" });
    this.problems = this.problems.filter(
      (candidate) => candidate.id !== problem.id
    );
  }

  <template>
    <DConditionalLoadingSpinner @condition={{eq this.problems null}}>
      {{#if this.loadError}}
        <div
          class="alert alert-error admin-feature-problems__error"
          role="alert"
        >
          {{this.loadError}}
        </div>
      {{/if}}
      {{#if this.problems.length}}
        <DashboardSiteAdvice
          @onIgnore={{this.ignore}}
          @onRefresh={{this.load}}
          @problems={{this.problems}}
        />
      {{else}}
        <AdminConfigAreaEmptyList
          @ctaAction={{this.load}}
          @ctaLabel="admin.dashboard.refresh_problems"
          @emptyLabel="admin.new_navigation.problems.empty"
        />
      {{/if}}
    </DConditionalLoadingSpinner>
  </template>
}
