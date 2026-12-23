import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DButton from "discourse/ui-kit/d-button";

// The button that starts the design wizard over the current page, for sites it's
// offered on
// (Themes, and Setup wizard › Design wizard).
export default class AdminDesignWizardLaunch extends Component {
  @service currentUser;
  @service designWizard;
  @service router;

  @action
  launch() {
    this.designWizard.launch({ returnUrl: this.router.currentURL });
  }

  <template>
    {{#if this.currentUser.can_run_design_wizard}}
      <DButton
        class="btn-default admin-design-wizard-launch"
        @action={{this.launch}}
        @label="design_wizard.launch"
      />
    {{/if}}
  </template>
}
