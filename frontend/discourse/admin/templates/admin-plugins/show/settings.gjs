import Component from "@glimmer/component";
import { service } from "@ember/service";
import AdminAreaSettings from "discourse/admin/components/admin-area-settings";
import { currentFeatureTrail } from "discourse/admin/components/admin-feature-breadcrumbs";

export default class AdminPluginsShowSettings extends Component {
  @service currentUser;
  @service router;

  // Spike: a feature tab's settings have no filter (All settings does that)
  // and no "Settings" crumb (the trail ends with the feature, like core's).
  get inFeature() {
    return Boolean(
      currentFeatureTrail({
        currentUser: this.currentUser,
        router: this.router,
      })
    );
  }

  <template>
    <AdminAreaSettings
      @adminSettingsFilterChangedCallback={{@controller.adminSettingsFilterChangedCallback}}
      @filter={{@controller.filter}}
      @formKitRows={{@model.plugin.useHorizontalSettingsForm}}
      @hideFilter={{this.inFeature}}
      @path="/admin/plugins/{{@model.plugin.name}}/settings"
      @plugin={{@model.plugin.id}}
      @showBreadcrumb={{not this.inFeature}}
    />
  </template>
}
