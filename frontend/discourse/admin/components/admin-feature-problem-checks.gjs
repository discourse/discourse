import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import ProblemChecksList from "discourse/admin/components/admin-config-areas/problem-checks-list";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import { ajax } from "discourse/lib/ajax";

/**
 * Problem checks › Checks in its feature tab: loads what today's route loads,
 * and reloads after a check is ignored or watched.
 */
export default class AdminFeatureProblemChecks extends Component {
  @tracked problemChecks = null;

  @action
  async load() {
    this.problemChecks = await ajax("/admin/problem_checks.json");
  }

  <template>
    <AdminLoadedContent
      @load={{this.load}}
      @loaded={{this.problemChecks}}
      as |reload|
    >
      <ProblemChecksList
        @onChange={{reload}}
        @problemChecks={{this.problemChecks}}
      />
    </AdminLoadedContent>
  </template>
}
