import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import ProblemChecksList from "discourse/admin/components/admin-config-areas/problem-checks-list";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

// Spike: Advanced › Problem checks is today's problem checks list.
export default class AdminFeatureProblemChecks extends Component {
  @tracked problemChecks = null;

  constructor() {
    super(...arguments);
    this.load();
  }

  async load() {
    try {
      this.problemChecks = await ajax("/admin/problem_checks.json");
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <DConditionalLoadingSpinner @condition={{eq this.problemChecks null}}>
      <ProblemChecksList @problemChecks={{this.problemChecks}} />
    </DConditionalLoadingSpinner>
  </template>
}
