import Component from "@glimmer/component";
import AdminAreaSettings from "discourse/admin/components/admin-area-settings";
import AdminFeatureToggle from "discourse/admin/components/admin-feature-toggle";
import AdminSettingsForm from "discourse/admin/components/admin-settings-form";
import { adminIaForm } from "discourse/admin/lib/admin-ia-forms";
import { featureSettingsCount } from "discourse/admin/lib/admin-ia-registry";
import { toggleSettingFor } from "discourse/admin/lib/admin-ia-toggles";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import DEmptyState from "discourse/ui-kit/d-empty-state";
import { i18n } from "discourse-i18n";

// Spike: one tab of a feature page is a form: a purpose-built one, the tab's
// common settings as a simple form (grouped cards, one Save) where the tab
// defines its groups, or else as FormKit rows. An Advanced tab lists the
// feature's other settings as a dense list. "All settings" links to the bare
// settings UI (All settings, filtered to this tab, or to the feature from its
// Advanced tab). Legacy settings are only counted.
// Functionality that isn't a setting (lists, editors, logs) is today's page,
// embedded above the settings, or a button that opens it.

export default class AdminFeatureTab extends Component {
  get form() {
    return adminIaForm(this.args.item, this.args.tab);
  }

  get key() {
    return `${this.args.item?.id}/${this.args.tab.id}`;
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
    const toggles = [
      toggleSettingFor(this.args.item?.id),
      toggleSettingFor(this.args.item?.id, this.args.tab.id),
    ];
    return (this.args.settings.common ?? []).filter(
      (name) => !toggles.includes(name)
    );
  }

  get featureHasAdvancedTab() {
    return this.args.item?.tabs?.some((tab) => tab.advanced);
  }

  get settingsCount() {
    if (this.args.tab.advanced) {
      return featureSettingsCount(this.args.item);
    }
    const { common, advanced, form } = this.args.settings;
    return [common, advanced, form].flat().filter(Boolean).length;
  }

  // Worth leaving the tab for only when it shows part of its settings. In a
  // feature with an Advanced tab, that tab is the way out.
  get showAdvanced() {
    if (this.featureHasAdvancedTab) {
      return this.args.tab.advanced;
    }
    return this.settingsCount > this.common.length || this.legacyCount > 0;
  }

  get legacyCount() {
    return this.args.settings.legacy?.length ?? 0;
  }

  get advancedHref() {
    const key = this.args.tab.advanced ? this.args.item.id : this.key;
    return getURL(`/admin/all-settings?tab=${encodeURIComponent(key)}`);
  }

  get hasPage() {
    return (
      !this.form?.embedsPage &&
      Boolean(this.args.tab.route || this.args.tab.href)
    );
  }

  <template>
    <div class="admin-feature-tab" data-tab-id={{@tab.id}}>
      <div class="admin-feature-tab__bar">
        <AdminFeatureToggle
          @name={{@tab.name}}
          @setting={{toggleSettingFor @item.id @tab.id}}
        />
        {{#if this.showAdvanced}}
          <DButton
            class="btn-flat btn-small admin-feature-tab__advanced"
            @href={{this.advancedHref}}
            @icon="sliders"
            @translatedLabel={{i18n
              "admin.new_navigation.tab.advanced"
              count=this.settingsCount
            }}
          />
        {{/if}}
      </div>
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
