import Component from "@glimmer/component";
import AdminAreaSettings from "discourse/admin/components/admin-area-settings";
import AdminFeatureToggle from "discourse/admin/components/admin-feature-toggle";
import AdminSettingsForm from "discourse/admin/components/admin-settings-form";
import { adminIaForm } from "discourse/admin/lib/admin-ia-forms";
import { advancedTabGroups } from "discourse/admin/lib/admin-ia-registry";
import { toggleSettingFor } from "discourse/admin/lib/admin-ia-toggles";
import DButton from "discourse/ui-kit/d-button";
import DEmptyState from "discourse/ui-kit/d-empty-state";
import { i18n } from "discourse-i18n";

// Spike: one tab of a feature page is a form: a purpose-built one, the tab's
// common settings as a simple form (grouped cards, one Save) where the tab
// defines its groups, or else as FormKit rows. An Advanced tab lists the
// feature's other settings as a dense list, under the tabs they come from. Tabs don't link to All settings
// (it's in the sidebar and the command center). Legacy settings are only
// counted.
// Functionality that isn't a setting (lists, editors, logs) is today's page,
// embedded above the settings, or a button that opens it.

export default class AdminFeatureTab extends Component {
  get form() {
    return adminIaForm(this.args.item, this.args.tab);
  }

  get toggleSetting() {
    return toggleSettingFor(this.args.item?.id, this.args.tab.id);
  }

  // The feature's header already shows its description.
  get description() {
    const { description } = this.args.tab;
    return description === this.args.item?.description ? null : description;
  }

  get embeddedPage() {
    return this.form?.embedsPage ? this.form.component : null;
  }

  get inlineForm() {
    return this.form?.embedsPage ? null : this.form?.component;
  }

  // The feature's and the tab's on/off switches already edit their setting
  // (and save at once), so the list leaves it out.
  get common() {
    if (this.form?.ownsSettings) {
      return [];
    }
    const toggles = [toggleSettingFor(this.args.item?.id), this.toggleSetting];
    return (this.args.settings.common ?? []).filter(
      (name) => !toggles.includes(name)
    );
  }

  // An Advanced tab heads its settings with the tabs they come from.
  get groups() {
    return advancedTabGroups(this.args.item, this.args.tab);
  }

  get legacyCount() {
    return this.args.settings.legacy?.length ?? 0;
  }

  get hasPage() {
    return (
      !this.form?.embedsPage &&
      Boolean(this.args.tab.route || this.args.tab.href)
    );
  }

  <template>
    <div class="admin-feature-tab" data-tab-id={{@tab.id}}>
      {{#if this.toggleSetting}}
        <div class="admin-feature-tab__bar">
          <AdminFeatureToggle
            @name={{@tab.name}}
            @setting={{this.toggleSetting}}
          />
        </div>
      {{/if}}
      {{#if this.description}}
        <p class="admin-feature-tab__description">{{this.description}}</p>
      {{/if}}
      {{#if @tab.stub}}
        <DEmptyState
          @body={{i18n "admin.new_navigation.tab.coming_soon_body"}}
          @icon={{@item.icon}}
          @identifier="admin-feature-stub"
          @title={{i18n "admin.new_navigation.tab.coming_soon"}}
        />
      {{else if this.embeddedPage}}
        <div class="admin-feature-tab__page-embed">
          <this.embeddedPage
            @onChangeQueryParams={{@onChangeQueryParams}}
            @queryParams={{@queryParams}}
          />
        </div>
      {{else if this.hasPage}}
        <DButton
          class="btn-default admin-feature-tab__page"
          @href={{@tab.href}}
          @icon="arrow-right"
          @route={{@tab.route}}
          @routeModels={{@tab.routeModels}}
          @translatedLabel={{i18n
            "admin.new_navigation.tab.manage"
            name=@tab.name
          }}
        />
      {{/if}}

      {{#if this.common.length}}
        {{#if this.form.simpleForm}}
          <AdminSettingsForm
            @groups={{this.form.groups}}
            @names={{this.common}}
          />
        {{else}}
          <AdminAreaSettings
            @formKitRows={{not @tab.advanced}}
            @groups={{this.groups}}
            @hideFilter={{true}}
            @names={{this.common}}
            @showBreadcrumb={{false}}
          />
        {{/if}}
      {{/if}}

      {{#if this.inlineForm}}
        <this.inlineForm />
      {{/if}}

      {{#if this.legacyCount}}
        <p class="admin-feature-tab__legacy">
          {{i18n
            "admin.new_navigation.tab.legacy_hidden"
            count=this.legacyCount
          }}
        </p>
      {{/if}}
    </div>
  </template>
}
