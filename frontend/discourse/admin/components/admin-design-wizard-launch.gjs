import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";

// Starts the design wizard over the current page, for sites it's offered on
// (Setup wizard › Design wizard in the new admin navigation).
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
      <div class="admin-design-wizard-launch" ...attributes>
        <DButton
          class="btn-default admin-design-wizard-launch__button"
          @action={{this.launch}}
          @icon="wand-magic"
          @label="design_wizard.launch"
        />
        <span class="admin-design-wizard-launch__description">
          {{i18n "design_wizard.launch_description"}}
        </span>
      </div>
    {{/if}}
  </template>
}
