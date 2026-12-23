import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminConfigAreaEmptyList from "discourse/admin/components/admin-config-area-empty-list";
import AdminFilteredSiteSettings from "discourse/admin/components/admin-filtered-site-settings";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import AdminSiteSettingsChangesBanner from "discourse/admin/components/admin-site-settings-changes-banner";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import { i18n } from "discourse-i18n";

export default class AdminAreaSettings extends Component {
  @service adminSiteSettingStore;

  @tracked settings;

  get showBreadcrumb() {
    return this.args.showBreadcrumb ?? true;
  }

  // Which settings these are: other ones load from scratch.
  get source() {
    const { area, categories, names, plugin } = this.args;
    return JSON.stringify({
      filter_area: area,
      plugin,
      categories,
      filter_names: names,
    });
  }

  get filter() {
    return this.args.filter ?? "";
  }

  @action
  adminSettingsFilterChangedCallback(filterData) {
    this.args.adminSettingsFilterChangedCallback?.(filterData.filter);
  }

  @action
  async loadSettings() {
    const { source } = this;
    this.settings = null;
    const siteSettings = await this.adminSiteSettingStore.load(
      JSON.parse(source)
    );
    if (source !== this.source) {
      return;
    }
    this.settings =
      this.args.plugin && !this.args.area
        ? this.#groupBySection(siteSettings)
        : [this.#untitledGroup(siteSettings)];
  }

  #untitledGroup(siteSettings) {
    return { nameKey: "all_results", siteSettings };
  }

  #groupBySection(siteSettings) {
    const groups = new Map();
    const unsectionedSettings = [];

    for (const setting of siteSettings) {
      const section = setting.section;

      if (!section) {
        unsectionedSettings.push(setting);
        continue;
      }

      if (!groups.has(section)) {
        groups.set(section, {
          name: i18n(`admin.site_settings.sections.${section}`),
          nameKey: section,
          siteSettings: [],
        });
      }

      groups.get(section).siteSettings.push(setting);
    }

    if (unsectionedSettings.length) {
      groups.set(
        "",
        groups.size
          ? {
              name: i18n("admin.site_settings.sections.ungrouped"),
              nameKey: "",
              siteSettings: unsectionedSettings,
            }
          : this.#untitledGroup(unsectionedSettings)
      );
    }

    return [...groups.values()];
  }

  <template>
    {{#if this.showBreadcrumb}}
      <DBreadcrumbsItem @label={{i18n "settings"}} @path={{@path}} />
    {{/if}}

    <div class="admin-config-area__settings">
      {{#each (array this.source) key="@identity"}}
        <AdminLoadedContent
          @load={{this.loadSettings}}
          @loaded={{this.settings}}
        >
          {{#if this.settings.length}}
            <AdminFilteredSiteSettings
              @hideFilter={{@hideFilter}}
              @initialFilter={{this.filter}}
              @onFilterChanged={{this.adminSettingsFilterChangedCallback}}
              @settings={{this.settings}}
            >{{yield}}</AdminFilteredSiteSettings>
          {{else}}
            <AdminConfigAreaEmptyList
              @emptyLabelTranslated={{i18n "admin.settings.not_found"}}
            />
          {{/if}}
        </AdminLoadedContent>
      {{/each}}
    </div>

    <AdminSiteSettingsChangesBanner />
  </template>
}
