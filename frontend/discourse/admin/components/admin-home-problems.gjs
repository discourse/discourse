import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DashboardSiteAdvice from "discourse/admin/components/dashboard/site-advice";
import AdminDashboard from "discourse/admin/models/admin-dashboard";
import { ajax } from "discourse/lib/ajax";
import getURL from "discourse/lib/get-url";

const LIMIT = 3;

// Spike: what needs attention now, on Home: the most urgent problems, with a
// link to them all (Problem checks › Problems). Nothing when all is well.
export default class AdminHomeProblems extends Component {
  @tracked problems = [];

  allProblemsUrl = getURL("/admin/features/problem-checks/problems");

  constructor() {
    super(...arguments);
    this.load();
  }

  async load() {
    try {
      this.problems = (await AdminDashboard.fetchProblems()).problems ?? [];
    } catch {
      // Problem checks says why they can't load.
    }
  }

  @action
  async ignore(problem) {
    await ajax(`/admin/admin_notices/${problem.id}`, { type: "DELETE" });
    this.problems = this.problems.filter(({ id }) => id !== problem.id);
  }

  <template>
    {{#if this.problems.length}}
      <DashboardSiteAdvice
        @limit={{LIMIT}}
        @onIgnore={{this.ignore}}
        @problems={{this.problems}}
        @viewAllUrl={{this.allProblemsUrl}}
      />
    {{/if}}
  </template>
}
