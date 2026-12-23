import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import AdminConfigAreaEmptyList from "discourse/admin/components/admin-config-area-empty-list";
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
      {{#if this.problemChecks.length}}
        <ProblemChecksList
          @onChange={{reload}}
          @problemChecks={{this.problemChecks}}
        />
      {{else}}
        <AdminConfigAreaEmptyList
          @emptyLabel="admin.new_navigation.problems.no_checks"
        />
      {{/if}}
    </AdminLoadedContent>
  </template>
}
