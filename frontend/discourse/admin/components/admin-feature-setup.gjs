import Component from "@glimmer/component";
import { service } from "@ember/service";
import { isEmpty } from "@ember/utils";
import AdminFeatureToggle from "discourse/admin/components/admin-feature-toggle";
import { featureUrl } from "discourse/admin/lib/admin-ia-destination";
import { findAdminIaFeature } from "discourse/admin/lib/admin-ia-registry";
import { toggleSettingFor } from "discourse/lib/admin-ia-sections";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";

// Spike: the end of a feature's Set up card: its switch, next to what it needs,
// and what it's still missing. `@settings` are the card's fields.
export default class AdminFeatureSetup extends Component {
  @service adminFeatureToggles;
  @service currentUser;

  get setting() {
    return toggleSettingFor(this.args.item.id);
  }

  get missing() {
    const toggles = this.adminFeatureToggles;
    const reason = toggles.missingSetup(this.setting);
    const unfilled = this.args.settings?.some(
      (setting) => isEmpty(setting.value) || setting.hasPendingChanges
    );
    return reason && unfilled && !toggles.isOn(this.setting)
      ? i18n("admin.new_navigation.toggle.fill_in_first")
      : reason;
  }

  // The feature that has to be on first.
  get requiredFeature() {
    const { setupFeature } = this.args.item;
    return (
      setupFeature && findAdminIaFeature(setupFeature, this.currentUser)?.item
    );
  }

  <template>
    <div class="admin-feature-setup">
      <div class="admin-feature-setup__switch">
        <span class="admin-feature-setup__name">{{@item.name}}</span>
        <AdminFeatureToggle
          @inSetupCard={{true}}
          @name={{@item.name}}
          @setting={{this.setting}}
        />
      </div>
      {{#if this.missing}}
        <p class="admin-feature-setup__missing">{{this.missing}}</p>
      {{/if}}
      {{#if this.requiredFeature}}
        <DButton
          class="btn-default admin-feature-setup__feature"
          @href={{getURL (featureUrl this.requiredFeature)}}
          @translatedLabel={{i18n
            "admin.new_navigation.toggle.open_feature"
            name=this.requiredFeature.name
          }}
        />
      {{/if}}
    </div>
  </template>
}
