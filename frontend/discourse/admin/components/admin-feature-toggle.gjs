import Component from "@glimmer/component";
import { service } from "@ember/service";
import { settingHomes } from "discourse/admin/lib/admin-ia-all-settings";
import getURL from "discourse/lib/get-url";
import DToggleSwitch from "discourse/ui-kit/d-toggle-switch";
import { i18n } from "discourse-i18n";

// Spike: switches a feature on or off with its enabling site setting, and
// says On, Off or Needs setup (OV2, post 116): a feature that can't be turned
// on yet has its switch disabled, linking to where it's set up (`@setupUrl`,
// or the tab with the setting). Renders nothing when the site doesn't have
// that setting, or for moderators, who can't change site settings.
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

  get needsSetup() {
    return this.adminFeatureToggles.needsSetup(this.args.setting);
  }

  get setupUrl() {
    if (this.args.setupUrl) {
      return this.args.setupUrl;
    }
    const home = settingHomes().get(this.args.setting);
    return getURL(
      home?.url ?? `/admin/all-settings?filter=${this.args.setting}`
    );
  }

  <template>
    {{#if this.available}}
      <div class="admin-feature-toggle" data-setting={{@setting}}>
        <DToggleSwitch
          aria-label={{i18n "admin.new_navigation.toggle.label" name=@name}}
          disabled={{if this.needsSetup true}}
          @state={{this.isOn}}
          {{on "click" this.toggle}}
        />
        {{#if this.needsSetup}}
          <a
            class="admin-feature-toggle__setup"
            href={{this.setupUrl}}
            title={{this.needsSetup}}
          >{{i18n "admin.new_navigation.toggle.needs_setup"}}</a>
        {{else}}
          <span aria-hidden="true" class="admin-feature-toggle__state">
            {{if
              this.isOn
              (i18n "admin.new_navigation.toggle.state_on")
              (i18n "admin.new_navigation.toggle.state_off")
            }}
          </span>
        {{/if}}
      </div>
    {{/if}}
  </template>
}
