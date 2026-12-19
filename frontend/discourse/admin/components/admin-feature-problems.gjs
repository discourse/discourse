import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import AdminConfigAreaEmptyList from "discourse/admin/components/admin-config-area-empty-list";
import DashboardSiteAdvice from "discourse/admin/components/dashboard/site-advice";
import AdminDashboard from "discourse/admin/models/admin-dashboard";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

/**
 * Problem checks › Problems in its feature tab: what needs attention now,
 * as the dashboard's site advice lists it, loaded and ignored the same way.
 */
export default class AdminFeatureProblems extends Component {
  @tracked problems = [];
  @tracked loading = true;

  constructor() {
    super(...arguments);
    this.refresh();
  }

  @action
  async refresh() {
    try {
      const model = await AdminDashboard.fetchProblems();
      this.problems = model.problems ?? [];
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.loading = false;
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
    <DConditionalLoadingSpinner @condition={{this.loading}}>
      {{#if this.problems.length}}
        <DashboardSiteAdvice
          @onIgnore={{this.ignore}}
          @onRefresh={{this.refresh}}
          @problems={{this.problems}}
        />
      {{else}}
        <AdminConfigAreaEmptyList
          @ctaAction={{this.refresh}}
          @ctaLabel="admin.dashboard.refresh_problems"
          @emptyLabel="admin.new_navigation.problems.empty"
        />
      {{/if}}
    </DConditionalLoadingSpinner>
  </template>
}
