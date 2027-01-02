import Component from "@glimmer/component";
import { service } from "@ember/service";
import { settingHomes } from "discourse/admin/lib/admin-ia-all-settings";
import PluginOutlet from "discourse/components/plugin-outlet";
import lazyHash from "discourse/helpers/lazy-hash";
import getURL from "discourse/lib/get-url";
import DPill from "discourse/ui-kit/d-pill";
import DToggleSwitch from "discourse/ui-kit/d-toggle-switch";
import { i18n } from "discourse-i18n";

const Switch = <template>
  <DToggleSwitch
    aria-label={{i18n "admin.new_navigation.toggle.label" name=@name}}
    disabled={{if (or @toggle.needsSetup @toggle.locked) true}}
    @state={{@toggle.isOn}}
    {{on "click" @toggle.toggle}}
  />
  <span aria-hidden="true" class="admin-feature-toggle__state">
    {{if
      @toggle.isOn
      (i18n "admin.new_navigation.toggle.state_on")
      (i18n "admin.new_navigation.toggle.state_off")
    }}
  </span>
</template>;

// Spike: switches a feature on or off with its enabling site setting, and
// says On or Off. A feature that can't be turned on yet says "Needs setup"
// instead, linking to where it's set up (`@setupUrl`, or the tab with the
// setting); its Set up card (`@inSetupCard`) keeps the switch, disabled. Renders nothing when the site doesn't have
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

  // What it's missing doesn't matter while the site can't use it.
  get saysNeedsSetup() {
    return this.needsSetup && !this.locked && !this.args.inSetupCard;
  }

  // Its setting, when the server says the site can't change it.
  get locked() {
    return this.adminFeatureToggles.lockedSetting(this.args.setting);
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

  // Hosting can put its own control where Discourse ID's switch is.
  get outlet() {
    return this.args.setting === "enable_discourse_id"
      ? "discourse-id-toggle"
      : null;
  }

  <template>
    {{#if this.available}}
      <div class="admin-feature-toggle" data-setting={{@setting}}>
        {{#if this.saysNeedsSetup}}
          <a class="admin-feature-toggle__setup" href={{this.setupUrl}}>
            <DPill
              title={{this.needsSetup}}
              @label={{i18n "admin.new_navigation.toggle.needs_setup"}}
              @type="neutral"
            />
          </a>
        {{else if this.outlet}}
          <PluginOutlet
            @name={{this.outlet}}
            @outletArgs={{lazyHash enabled=this.isOn toggleEnabled=this.toggle}}
          >
            <Switch @name={{@name}} @toggle={{this}} />
          </PluginOutlet>
        {{else}}
          <Switch @name={{@name}} @toggle={{this}} />
        {{/if}}
        {{! Why it's locked, as its setting would say in a form }}
        {{#if (and this.locked (not @inSetupCard))}}
          <PluginOutlet
            @name="site-setting-after-label"
            @outletArgs={{lazyHash setting=this.locked}}
          />
          <PluginOutlet
            @name="site-setting-after-description"
            @outletArgs={{lazyHash setting=this.locked}}
          />
        {{/if}}
      </div>
    {{/if}}
  </template>
}
