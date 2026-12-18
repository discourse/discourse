import Component from "@glimmer/component";
import { service } from "@ember/service";
import AdminFeatureToggle from "discourse/admin/components/admin-feature-toggle";
import { featureSettingNames } from "discourse/admin/lib/admin-ia-registry";
import { toggleSettingFor } from "discourse/admin/lib/admin-ia-toggles";

// Spike: a feature page's switch, the same control as its card's, with how
// many settings the feature has and how many were changed.
export default class AdminFeatureStatusBar extends Component {
  @service adminFeatureSettings;
  @service adminFeatureToggles;
  @service currentUser;

  constructor() {
    super(...arguments);
    if (this.setting && this.currentUser?.admin) {
      this.adminFeatureToggles.load();
      this.adminFeatureSettings.load(this.settingNames);
    }
  }

  get setting() {
    return toggleSettingFor(this.args.item.id);
  }

  get settingNames() {
    return featureSettingNames(this.args.item);
  }

  get available() {
    return (
      Boolean(this.currentUser?.admin && this.setting) &&
      this.adminFeatureToggles.has(this.setting)
    );
  }

  get summary() {
    return this.adminFeatureSettings.summary(this.settingNames);
  }

  <template>
    {{#if this.available}}
      <div class="admin-feature-status">
        <AdminFeatureToggle @name={{@item.name}} @setting={{this.setting}} />
        {{#if this.summary}}
          <span class="admin-feature-status__summary">{{this.summary}}</span>
        {{/if}}
      </div>
    {{/if}}
  </template>
}
