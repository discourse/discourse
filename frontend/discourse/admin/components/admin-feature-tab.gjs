import Component from "@glimmer/component";
import { service } from "@ember/service";
import AdminAreaSettings from "discourse/admin/components/admin-area-settings";
import AdminFeatureToggle from "discourse/admin/components/admin-feature-toggle";
import AdminSettingsForm from "discourse/admin/components/admin-settings-form";
import {
  adminIaForm,
  showsSimpleForm,
} from "discourse/admin/lib/admin-ia-forms";
import { toggleSettingFor } from "discourse/admin/lib/admin-ia-plugin-features";
import { pageClassNames } from "discourse/admin/lib/admin-page-class-names";
import PluginOutlet from "discourse/components/plugin-outlet";
import lazyHash from "discourse/helpers/lazy-hash";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import DEmptyState from "discourse/ui-kit/d-empty-state";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { i18n } from "discourse-i18n";

// One tab of a feature page: what the tab renders of its own (an Overview) or
// a button to today's page for what isn't a setting (lists, editors, logs),
// the tab's settings (a simple form with its common and form-level ones, or
// today's list of the common ones under a purpose-built form). Tabs don't link
// to All settings: it's in the sidebar and the command center.
export default class AdminFeatureTab extends Component {
  @service router;

  get form() {
    return adminIaForm(this.args.item, this.args.tab);
  }

  get simpleForm() {
    return showsSimpleForm(this.args.item, this.args.tab);
  }

  get embeddedPage() {
    return this.form?.embedsPage ? this.form.component : null;
  }

  // The page's own styles (and themes') are scoped to these classes.
  get pageClasses() {
    const { route, routeModels } = this.args.tab;
    return pageClassNames(this.router, route, routeModels);
  }

  // A purpose-built form that isn't a page leads the tab's settings list.
  get inlineForm() {
    return this.form?.embedsPage ? null : this.form?.component;
  }

  get toggleSetting() {
    return toggleSettingFor(this.args.item?.id, this.args.tab.id);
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

  get legacyCount() {
    return this.args.settings.legacy?.length ?? 0;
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
    const toggles = [toggleSettingFor(this.args.item?.id), this.toggleSetting];
    return (names ?? []).filter((name) => !toggles.includes(name));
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
        <div
          class={{dConcatClass
            "admin-feature-tab__page-embed"
            (if this.form.isForm "--form")
            this.pageClasses
          }}
        >
          {{! A link to the open tab with other filters opens it again }}
          {{#each (array @openings) key="@identity"}}
            <this.embeddedPage
              @item={{@item}}
              @onChangeQueryParams={{@onChangeQueryParams}}
              @queryParams={{@queryParams}}
              @tab={{@tab}}
            />
          {{/each}}
        </div>
      {{else if this.hasPage}}
        <DButton
          class="btn-default admin-feature-tab__page"
          @href={{if @tab.href (getURL @tab.href)}}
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
          >
            {{#if this.inlineForm}}
              <this.inlineForm />
            {{/if}}
          </AdminAreaSettings>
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
