import Component from "@glimmer/component";
import { service } from "@ember/service";
import AdminAreaSettings from "discourse/admin/components/admin-area-settings";
import { currentFeatureTrail } from "discourse/admin/components/admin-feature-breadcrumbs";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";

export default class AdminPluginsShowSettings extends Component {
  @service currentUser;
  @service router;

  // Spike: a feature tab's settings have no filter (All settings does that)
  // and no "Settings" crumb (the trail ends with the feature, like core's).
  get trail() {
    return currentFeatureTrail({
      currentUser: this.currentUser,
      router: this.router,
    });
  }

  get inFeature() {
    return Boolean(this.trail);
  }

  // A plugin whose settings sit in a shared tab (Footnote in Composer ›
  // Formatting) is a page under that tab, named by its crumb and heading.
  get underSharedTab() {
    return this.trail && !this.trail.ownPage;
  }

  <template>
    {{#if this.underSharedTab}}
      <DBreadcrumbsItem
        @label={{@model.plugin.nameTitleized}}
        @path="/admin/plugins/{{@model.plugin.name}}/settings"
      />
      <div class="admin-plugin-settings__shared-tab-heading">
        <DPageSubheader @titleLabel={{@model.plugin.nameTitleized}} />
      </div>
    {{/if}}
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
