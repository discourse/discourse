import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { LinkTo } from "@ember/routing";
import { cancel } from "@ember/runloop";
import { service } from "@ember/service";
import AdminSiteSettingsChangesBanner from "discourse/admin/components/admin-site-settings-changes-banner";
import AdminSiteSettingsFilterControls from "discourse/admin/components/admin-site-settings-filter-controls";
import SiteSettingComponent from "discourse/admin/components/site-setting";
import {
  groupAllSettings,
  tabFilter,
} from "discourse/admin/lib/admin-ia-all-settings";
import SiteSettingFilter from "discourse/admin/lib/site-setting-filter";
import SiteSetting from "discourse/admin/models/site-setting";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import discourseDebounce from "discourse/lib/debounce";
import getURL from "discourse/lib/get-url";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

// Spike: every site setting, grouped by the tab it lives on. Without a
// filter only the group headings render, and a group's settings render when
// it's opened; a filter shows the groups with a match, open. Unchanged legacy
// settings only show up in a search.
export default class AdminAllSettings extends Component {
  @service adminSiteSettingStore;

  @tracked settings = [];
  @tracked loading = true;
  @tracked filter = "";
  @tracked onlyOverridden = false;

  @tracked expanded = new Set(this.args.tab ? [this.args.tab] : []);

  changeFilter = ({ filter, onlyOverridden }) => {
    cancel(this.#debounce);
    this.#debounce = discourseDebounce(
      this,
      () => {
        this.filter = filter ?? "";
        this.onlyOverridden = !!onlyOverridden;
      },
      100
    );
  };

  toggle = (key) => {
    const expanded = new Set(this.expanded);
    if (!expanded.delete(key)) {
      expanded.add(key);
    }
    this.expanded = expanded;
  };

  #debounce;

  constructor() {
    super(...arguments);
    this.load();
  }

  willDestroy() {
    super.willDestroy(...arguments);
    cancel(this.#debounce);
  }

  get tab() {
    return tabFilter(this.args.tab);
  }

  get isFiltering() {
    return this.filter !== "" || this.onlyOverridden;
  }

  get grouped() {
    return groupAllSettings(this.settings, {
      includeLegacy: this.isFiltering,
      names: this.tab?.names,
    });
  }

  get groups() {
    let groups = this.grouped.groups;
    if (this.isFiltering) {
      const byKey = new Map(groups.map((group) => [group.nameKey, group]));
      groups = new SiteSettingFilter(groups)
        .filterSettings(this.filter, {
          includeAllCategory: false,
          onlyOverridden: this.onlyOverridden,
        })
        .map((match) => ({ ...byKey.get(match.nameKey), ...match }));
    }

    return groups
      .map((group, index) => ({
        ...group,
        siteSettings: group.siteSettings.filter((setting) =>
          this.adminSiteSettingStore.isVisible(setting, this.filter)
        ),
        firstInSection: group.section !== groups[index - 1]?.section,
        open: this.isFiltering || this.expanded.has(group.nameKey),
      }))
      .filter((group) => group.siteSettings.length > 0);
  }

  async load() {
    try {
      const result = await ajax("/admin/site_settings.json");
      this.settings = result.site_settings.map((s) => SiteSetting.create(s));
      this.adminSiteSettingStore.register(this.settings);
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.loading = false;
    }
  }

  <template>
    <div class="admin-all-settings">
      {{#if this.tab}}
        <a class="admin-all-settings__back" href={{getURL this.tab.url}}>
          {{dIcon "arrow-left"}}
          {{i18n
            "admin.new_navigation.all_settings.back_to_tab"
            name=this.tab.item.name
          }}
        </a>
        <p class="admin-all-settings__tab">
          {{i18n
            "admin.new_navigation.all_settings.for_tab"
            name=this.tab.name
          }}
          <LinkTo @query={{hash tab=null}} @route="adminAllSettings">
            {{i18n "admin.new_navigation.all_settings.show_all"}}
          </LinkTo>
        </p>
      {{/if}}

      <AdminSiteSettingsFilterControls
        @initialFilter={{@initialFilter}}
        @onChangeFilter={{this.changeFilter}}
      />

      <DConditionalLoadingSpinner @condition={{this.loading}}>
        <section
          class="content-body admin-detail admin-all-settings__list form-horizontal settings"
        >
          {{#each this.groups key="nameKey" as |group|}}
            {{#if (and group.firstInSection group.section)}}
              <h2 class="admin-all-settings__section">{{group.section}}</h2>
            {{/if}}
            <div
              class="admin-all-settings__group {{if group.open '--open'}}"
              data-group={{group.nameKey}}
            >
              <button
                aria-expanded={{if group.open "true" "false"}}
                class="admin-all-settings__group-toggle"
                disabled={{this.isFiltering}}
                type="button"
                {{on "click" (fn this.toggle group.nameKey)}}
              >
                {{dIcon (if group.open "angle-down" "angle-right")}}
                <span class="admin-all-settings__group-name">
                  {{group.name}}
                </span>
                <span class="admin-all-settings__group-count">
                  {{i18n
                    "admin.new_navigation.all_settings.setting_count"
                    count=group.siteSettings.length
                  }}
                </span>
              </button>
              {{#if group.open}}
                {{#each group.siteSettings as |setting|}}
                  <SiteSettingComponent @setting={{setting}} />
                {{/each}}
              {{/if}}
            </div>
          {{else}}
            {{#unless this.loading}}
              <p class="admin-all-settings__empty">
                {{i18n "admin.site_settings.no_results"}}
              </p>
            {{/unless}}
          {{/each}}

          {{#if (and this.grouped.hiddenLegacy (not this.isFiltering))}}
            <p class="admin-all-settings__hidden">
              {{i18n
                "admin.new_navigation.all_settings.hidden_legacy"
                count=this.grouped.hiddenLegacy
              }}
            </p>
          {{/if}}
        </section>
      </DConditionalLoadingSpinner>
      <AdminSiteSettingsChangesBanner />
    </div>
  </template>
}
