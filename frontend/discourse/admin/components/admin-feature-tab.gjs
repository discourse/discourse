import Component from "@glimmer/component";
import AdminAreaSettings from "discourse/admin/components/admin-area-settings";
import AdminFeatureToggle from "discourse/admin/components/admin-feature-toggle";
import AdminSettingsForm from "discourse/admin/components/admin-settings-form";
import {
  adminIaForm,
  showsSimpleForm,
} from "discourse/admin/lib/admin-ia-forms";
import { toggleSettingFor } from "discourse/admin/lib/admin-ia-plugin-features";
import PluginOutlet from "discourse/components/plugin-outlet";
import lazyHash from "discourse/helpers/lazy-hash";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import DEmptyState from "discourse/ui-kit/d-empty-state";
import { i18n } from "discourse-i18n";

// One tab of a feature page: what the tab renders of its own (an Overview) or
// a button to today's page for what isn't a setting (lists, editors, logs),
// the tab's settings (a simple form with its common and form-level ones, or
// today's list of the common ones under a purpose-built form), and a link to
// all of the tab's settings in All settings.
export default class AdminFeatureTab extends Component {
  get form() {
    return adminIaForm(this.args.item, this.args.tab);
  }

  get simpleForm() {
    return showsSimpleForm(this.args.item, this.args.tab);
  }

  get embeddedPage() {
    return this.form?.embedsPage ? this.form.component : null;
  }

  get key() {
    return `${this.args.item?.id}/${this.args.tab.id}`;
  }

  // The feature's header already shows its description.
  get description() {
    const { description } = this.args.tab;
    return description === this.args.item?.description ? null : description;
  }

  // A page that edits the tab's settings itself replaces the list.
  get common() {
    if (this.form?.ownsSettings) {
      return [];
    }
    return this.#withoutToggles(this.args.settings.common);
  }

  // A simple form also shows the settings placed on the tab's form; today's
  // list under a purpose-built form only has the common ones.
  get shownSettings() {
    if (!this.simpleForm) {
      return this.common;
    }
    return [...this.common, ...this.#withoutToggles(this.args.settings.form)];
  }

  // The tab's declared cards; under an embedded page, an untitled card
  // wouldn't say whose settings these are.
  get formGroups() {
    if (this.form?.groups || !this.embeddedPage) {
      return this.form?.groups ?? null;
    }
    return [
      {
        id: "settings",
        heading: "admin.new_navigation.settings_form.groups.settings",
        settings: this.shownSettings,
      },
    ];
  }

  // Everything the All settings link opens for this tab: the common
  // settings, those a purpose-built form on the tab edits, and the advanced
  // ones (unchanged legacy settings are counted apart).
  get settingsCount() {
    const { common, form, advanced } = this.args.settings;
    return [common, form, advanced].flat().filter(Boolean).length;
  }

  // Worth leaving the tab for only when it shows part of its settings.
  get showAdvanced() {
    return (
      this.settingsCount > this.shownSettings.length || this.legacyCount > 0
    );
  }

  get legacyCount() {
    return this.args.settings.legacy?.length ?? 0;
  }

  get advancedHref() {
    return getURL(`/admin/all-settings?tab=${encodeURIComponent(this.key)}`);
  }

  // A tab that stands in for today's page has no button to it.
  get hasPage() {
    return (
      !this.form?.replacesPage &&
      Boolean(this.args.tab.route || this.args.tab.href)
    );
  }

  // The feature's and the tab's on/off switches already edit their setting
  // (and save at once), so the lists leave it out.
  #withoutToggles(names) {
    const toggles = [
      toggleSettingFor(this.args.item?.id),
      toggleSettingFor(this.args.item?.id, this.args.tab.id),
    ];
    return (names ?? []).filter((name) => !toggles.includes(name));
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
          @body={{@item.description}}
          @icon={{@item.icon}}
          @identifier="admin-feature-stub"
          @title={{i18n "admin.new_navigation.tab.coming_soon"}}
        />
      {{else if this.embeddedPage}}
        <div class="admin-feature-tab__page-embed">
          <this.embeddedPage
            @item={{@item}}
            @onChangeQueryParams={{@onChangeQueryParams}}
            @queryParams={{@queryParams}}
            @tab={{@tab}}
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

      {{#if this.shownSettings.length}}
        {{#if this.simpleForm}}
          <AdminSettingsForm
            @groups={{this.formGroups}}
            @names={{this.shownSettings}}
          >
            {{! A plugin's cards that build on the tab's settings follow them }}
            <PluginOutlet
              @name="admin-feature-tab-after-settings"
              @outletArgs={{lazyHash item=@item tab=@tab}}
            />
          </AdminSettingsForm>
        {{else}}
          <AdminAreaSettings
            @formKitRows={{true}}
            @hideFilter={{true}}
            @names={{this.common}}
            @showBreadcrumb={{false}}
          />
        {{/if}}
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
