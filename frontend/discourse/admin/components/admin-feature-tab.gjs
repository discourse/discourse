import Component from "@glimmer/component";
import AdminAreaSettings from "discourse/admin/components/admin-area-settings";
import AdminFeatureToggle from "discourse/admin/components/admin-feature-toggle";
import { adminIaForm } from "discourse/admin/lib/admin-ia-forms";
import { toggleSettingFor } from "discourse/admin/lib/admin-ia-toggles";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";

// Spike: one tab of a feature page is a form: a purpose-built one, or the
// tab's common settings. "Advanced settings" links to the bare settings UI
// (All settings, filtered to this tab). Legacy settings are only counted.
// Functionality that isn't a setting (lists, editors, logs) is today's page,
// embedded above the settings, or a button that opens it.
export default class AdminFeatureTab extends Component {
  get form() {
    return adminIaForm(this.args.item, this.args.tab);
  }

  get key() {
    return `${this.args.item?.id}/${this.args.tab.id}`;
  }

  get embeddedPage() {
    return this.form?.embedsPage ? this.form.component : null;
  }

  get inlineForm() {
    return this.form?.embedsPage ? null : this.form?.component;
  }

  get common() {
    return this.form?.ownsSettings ? [] : (this.args.settings.common ?? []);
  }

  get settingsCount() {
    const { common, advanced, form } = this.args.settings;
    return [common, advanced, form].flat().filter(Boolean).length;
  }

  get legacyCount() {
    return this.args.settings.legacy?.length ?? 0;
  }

  get advancedHref() {
    return getURL(`/admin/all-settings?tab=${encodeURIComponent(this.key)}`);
  }

  get hasPage() {
    return (
      !this.form?.embedsPage &&
      Boolean(this.args.tab.route || this.args.tab.href)
    );
  }

  <template>
    <div class="admin-feature-tab" data-tab-id={{@tab.id}}>
      <AdminFeatureToggle
        @name={{@tab.name}}
        @setting={{toggleSettingFor @item.id @tab.id}}
      />
      {{#if @tab.description}}
        <p class="admin-feature-tab__description">{{@tab.description}}</p>
      {{/if}}

      {{#if this.embeddedPage}}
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
          @icon="up-right-from-square"
          @route={{@tab.route}}
          @routeModels={{@tab.routeModels}}
          @translatedLabel={{i18n
            "admin.new_navigation.tab.manage"
            name=@tab.name
          }}
        />
      {{/if}}

      {{#if this.common.length}}
        <AdminAreaSettings @names={{this.common}} @showBreadcrumb={{false}} />
      {{/if}}

      {{#if this.inlineForm}}
        <this.inlineForm />
      {{/if}}

      {{#if this.settingsCount}}
        <DButton
          class="btn-flat admin-feature-tab__advanced"
          @href={{this.advancedHref}}
          @icon="sliders"
          @translatedLabel={{i18n
            "admin.new_navigation.tab.advanced"
            count=this.settingsCount
          }}
        />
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
