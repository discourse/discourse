import Component from "@glimmer/component";
import { cached } from "@glimmer/tracking";
import { service } from "@ember/service";
import AdminAreaSettings from "discourse/admin/components/admin-area-settings";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import AdminFeaturePageOutlet from "discourse/admin/components/admin-feature-page-outlet";
import AdminFeatureSetup from "discourse/admin/components/admin-feature-setup";
import AdminSettingsForm from "discourse/admin/components/admin-settings-form";
import { adminTabKind } from "discourse/admin/lib/admin-ia-destination";
import {
  adminIaForm,
  setupGroup,
  showsSimpleForm,
} from "discourse/admin/lib/admin-ia-forms";
import { pageClassNamesFor } from "discourse/admin/lib/admin-page-class-names";
import PluginOutlet from "discourse/components/plugin-outlet";
import lazyHash from "discourse/helpers/lazy-hash";
import { toggleSettingFor } from "discourse/lib/admin-ia-sections";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import DEmptyState from "discourse/ui-kit/d-empty-state";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { i18n } from "discourse-i18n";

// Spike: one tab of a feature page is a form: a purpose-built one, or the
// tab's common settings as a simple form (cards, one Save), the default, or
// as a dense list where its form asks for one. An Advanced tab lists the feature's other
// settings as one dense list. Tabs don't link to All settings
// (it's in the sidebar and the command center). Legacy settings are only
// counted.
// Functionality that isn't a setting (lists, editors, logs) is today's page,
// embedded above the settings, or a button that opens it.

export default class AdminFeatureTab extends Component {
  @service router;

  get form() {
    return adminIaForm(this.args.item, this.args.tab);
  }

  get simpleForm() {
    return showsSimpleForm(this.args.item, this.args.tab);
  }

  // The feature's header already shows its description.
  get description() {
    const { description } = this.args.tab;
    return description === this.args.item?.description ? null : description;
  }

  get embeddedPage() {
    return this.form?.embedsPage ? this.form.component : null;
  }

  // The page's own styles (and themes') are scoped to these classes.
  get pageClasses() {
    const { route, routeModels } = this.args.tab;
    return pageClassNamesFor(this.router, route, routeModels);
  }

  // A purpose-built form that isn't a page leads the tab's settings list.
  get inlineForm() {
    return this.form?.embedsPage ? null : this.form?.component;
  }

  get common() {
    if (this.form?.ownsSettings) {
      return [];
    }
    return this.#withoutSwitch(this.args.settings.common);
  }

  // A simple form also shows the settings placed on the tab's form.
  get formNames() {
    return [...this.common, ...this.#withoutSwitch(this.args.settings.form)];
  }

  // Under an embedded page, an untitled card wouldn't say whose settings
  // these are.
  @cached
  get formGroups() {
    const { item, tab } = this.args;
    if (tab.setup) {
      return [
        setupGroup(item, { titled: !tab.setupOnly }),
        ...(this.form?.groups ?? []),
      ];
    }
    if (this.form?.groups || !this.embeddedPage) {
      return this.form?.groups;
    }
    return [
      {
        id: "settings",
        heading: "admin.new_navigation.settings_form.groups.settings",
        settings: this.formNames,
      },
    ];
  }

  // What it needs is another feature, so there's nothing to fill in.
  get setupWithoutSettings() {
    return this.args.tab.setup && !this.args.item.setupSettings;
  }

  get legacyCount() {
    return this.args.settings.legacy?.length ?? 0;
  }

  get kind() {
    return adminTabKind(this.args.item, this.args.tab);
  }

  // A tab whose page is elsewhere still shows a way there when it's opened
  // directly (a feature opens on its first tab).
  get linksToPage() {
    return (
      this.kind === "link" ||
      (this.kind === "ui" &&
        !this.embeddedPage &&
        Boolean(this.args.tab.route || this.args.tab.href))
    );
  }

  // What the tab lists: a simple form's settings include those placed on its
  // form, a list only has the common ones.
  get shownSettings() {
    return this.simpleForm ? this.formNames : this.common;
  }

  // The feature's switch in the header already edits its setting (and saves at
  // once), so the lists leave it out.
  #withoutSwitch(names) {
    const setting = toggleSettingFor(this.args.item?.id);
    return (names ?? []).filter((name) => name !== setting);
  }

  <template>
    <div class="admin-feature-tab" data-tab-id={{@tab.id}}>
      <AdminFeaturePageOutlet @item={{@item}} @tab={{@tab}}>
        {{#if this.description}}
          <p class="admin-feature-tab__description">{{this.description}}</p>
        {{/if}}
        {{#if (eq this.kind "stub")}}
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
                @onChangeQueryParams={{@onChangeQueryParams}}
                @queryParams={{@queryParams}}
              />
            {{/each}}
          </div>
        {{else if this.linksToPage}}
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

        {{#if this.setupWithoutSettings}}
          <div class="admin-feature-tab__page-embed --form">
            <AdminConfigAreaCard
              class="admin-settings-form__card"
              data-group="setup"
              @heading={{unless
                @tab.setupOnly
                "admin.new_navigation.settings_form.groups.setup"
              }}
            >
              <:content><AdminFeatureSetup @item={{@item}} /></:content>
            </AdminConfigAreaCard>
          </div>
        {{/if}}

        {{#if this.shownSettings.length}}
          {{#if this.simpleForm}}
            <AdminSettingsForm
              @groups={{this.formGroups}}
              @names={{this.formNames}}
            >
              {{! A plugin's cards that build on the tab's settings follow them }}
              <PluginOutlet
                @name="admin-feature-tab-after-settings"
                @outletArgs={{lazyHash item=@item tab=@tab}}
              />
            </AdminSettingsForm>
          {{else}}
            <AdminAreaSettings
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
      </AdminFeaturePageOutlet>
    </div>
  </template>
}
