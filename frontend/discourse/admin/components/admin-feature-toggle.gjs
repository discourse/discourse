import Component from "@glimmer/component";
import { service } from "@ember/service";
import DToggleSwitch from "discourse/ui-kit/d-toggle-switch";
import { i18n } from "discourse-i18n";

// Spike: switches a feature on or off with its enabling site setting. Renders
// nothing when the site doesn't have that setting, or for moderators, who
// can't change site settings.
export default class AdminFeatureToggle extends Component {
  @service adminFeatureToggles;
  @service currentUser;

  toggle = () =>
    this.adminFeatureToggles.toggle(this.args.setting, this.args.name);

  constructor() {
    super(...arguments);
    if (this.args.setting && this.currentUser?.admin) {
      this.adminFeatureToggles.load();
    }
  }

  get available() {
    return (
      Boolean(this.currentUser?.admin && this.args.setting) &&
      this.adminFeatureToggles.has(this.args.setting)
    );
  }

  get isOn() {
    return this.adminFeatureToggles.isOn(this.args.setting);
  }

  <template>
    {{#if this.available}}
      <div class="admin-feature-toggle" data-setting={{@setting}}>
        <DToggleSwitch
          aria-label={{i18n "admin.new_navigation.toggle.label" name=@name}}
          @state={{this.isOn}}
          {{on "click" this.toggle}}
        />
        <span aria-hidden="true" class="admin-feature-toggle__state">
          {{if
            this.isOn
            (i18n "admin.new_navigation.toggle.state_on")
            (i18n "admin.new_navigation.toggle.state_off")
          }}
        </span>
      </div>
    {{/if}}
  </template>
}
