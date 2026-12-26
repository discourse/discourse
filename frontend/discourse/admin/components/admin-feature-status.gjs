import Component from "@glimmer/component";
import { service } from "@ember/service";
import { toggleSettingFor } from "discourse/lib/admin-ia-sections";
import DPill from "discourse/ui-kit/d-pill";
import { i18n } from "discourse-i18n";

// Spike: says on a feature's card that it's off, or needs setup before it can
// be turned on; nothing while it's on. Its page's header has the switch.
export default class AdminFeatureStatus extends Component {
  @service adminFeatureToggles;
  @service currentUser;

  constructor() {
    super(...arguments);
    if (this.setting) {
      this.adminFeatureToggles.load();
    }
  }

  // Only admins can load the settings.
  get setting() {
    const { item } = this.args;
    return (
      this.currentUser?.admin &&
      (item.shortcut ? item.statusSetting : toggleSettingFor(item.id))
    );
  }

  get isOff() {
    const { setting, adminFeatureToggles: toggles } = this;
    return setting && toggles.has(setting) && !toggles.isOn(setting);
  }

  get needsSetup() {
    return this.adminFeatureToggles.needsSetup(this.setting);
  }

  <template>
    {{#if this.isOff}}
      <DPill
        class="admin-feature-card__badge --status"
        title={{this.needsSetup}}
        @label={{if
          this.needsSetup
          (i18n "admin.new_navigation.toggle.needs_setup")
          (i18n "admin.new_navigation.toggle.state_off")
        }}
        @type="neutral"
      />
    {{/if}}
  </template>
}
