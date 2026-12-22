import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import AdminConfigAreaEmptyList from "discourse/admin/components/admin-config-area-empty-list";
import DashboardSiteAdvice from "discourse/admin/components/dashboard/site-advice";
import AdminDashboard from "discourse/admin/models/admin-dashboard";
import { ajax } from "discourse/lib/ajax";
import { extractError, popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

/**
 * Problem checks › Problems in its feature tab: what needs attention now,
 * as the dashboard's site advice lists it, loaded and ignored the same way.
 */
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
    try {
      await ajax(`/admin/admin_notices/${problem.id}`, { type: "DELETE" });
      this.problems = this.problems.filter(
        (candidate) => candidate.id !== problem.id
      );
    } catch (error) {
      popupAjaxError(error);
    }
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
      {{else if this.loadError}}
        <DButton
          class="btn-default btn-small admin-feature-problems__retry"
          @action={{this.load}}
          @label="admin.dashboard.refresh_problems"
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
