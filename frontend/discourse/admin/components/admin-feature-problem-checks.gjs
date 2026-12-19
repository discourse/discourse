import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import ProblemChecksList from "discourse/admin/components/admin-config-areas/problem-checks-list";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

/**
 * Problem checks › Checks in its feature tab: loads what today's route loads,
 * and reloads after a check is ignored or watched.
 */
export default class AdminFeatureProblemChecks extends Component {
  @tracked problemChecks = null;
  @tracked loading = true;

  constructor() {
    super(...arguments);
    this.load();
  }

  @action
  async load() {
    try {
      this.problemChecks = await ajax("/admin/problem_checks.json");
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.loading = false;
    }
  }

  <template>
    <DConditionalLoadingSpinner @condition={{this.loading}}>
      {{#if this.problemChecks}}
        <ProblemChecksList
          @onChange={{this.load}}
          @problemChecks={{this.problemChecks}}
        />
      {{/if}}
    </DConditionalLoadingSpinner>
  </template>
}
