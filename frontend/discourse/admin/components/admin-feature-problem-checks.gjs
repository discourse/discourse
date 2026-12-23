import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import AdminConfigAreaEmptyList from "discourse/admin/components/admin-config-area-empty-list";
import ProblemChecksList from "discourse/admin/components/admin-config-areas/problem-checks-list";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import { ajax } from "discourse/lib/ajax";

// Spike: Problem checks › Checks is the problem checks list.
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
