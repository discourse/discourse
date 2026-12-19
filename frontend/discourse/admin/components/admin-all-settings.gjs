import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { LinkTo } from "@ember/routing";
import { cancel } from "@ember/runloop";
import { service } from "@ember/service";
import AdminSiteSettingsChangesBanner from "discourse/admin/components/admin-site-settings-changes-banner";
import AdminSiteSettingsFilterControls from "discourse/admin/components/admin-site-settings-filter-controls";
import SiteSettingComponent from "discourse/admin/components/site-setting";
import {
  groupAllSettings,
  settingHomes,
  settingSubheadings,
  tabFilter,
} from "discourse/admin/lib/admin-ia-all-settings";
import SiteSettingFilter from "discourse/admin/lib/site-setting-filter";
import SiteSetting from "discourse/admin/models/site-setting";
import BackButton from "discourse/components/back-button";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import discourseDebounce from "discourse/lib/debounce";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DEmptyState from "discourse/ui-kit/d-empty-state";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

// Spike: every site setting, grouped by the feature it lives in, under the
// feature page's tabs as subheadings (then Legacy). Without a filter only the
// feature headings render, and a feature's settings render when it's opened;
// a filter (two characters or more) shows the features with a match, open.
// Unchanged legacy settings only show up in a search.
const MIN_FILTER_LENGTH = 2;
const FILTER_DEBOUNCE_MS = 250;

export default class AdminAllSettings extends Component {
  @service adminSiteSettingStore;

  @tracked settings = [];
  @tracked loading = true;
  @tracked filter = "";
  @tracked onlyOverridden = false;

  @tracked
  expanded = new Set([tabFilter(this.args.tab)?.item.id].filter(Boolean));
  // Groups closed while filtering; a new filter opens them all again.
  @tracked collapsed = new Set();

  changeFilter = ({ filter, onlyOverridden }) => {
    cancel(this.#debounce);
    this.#debounce = discourseDebounce(
      this,
      () => {
        this.filter = filter ?? "";
        this.onlyOverridden = !!onlyOverridden;
        this.collapsed = new Set();
      },
      FILTER_DEBOUNCE_MS
    );
  };

  toggle = (key) => {
    const set = new Set(this.isFiltering ? this.collapsed : this.expanded);
    if (!set.delete(key)) {
      set.add(key);
    }
    if (this.isFiltering) {
      this.collapsed = set;
    } else {
      this.expanded = set;
    }
  };

  expandAll = () => (this.collapsed = new Set());

  collapseAll = () =>
    (this.collapsed = new Set(this.groups.map((group) => group.nameKey)));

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

  get textFilter() {
    const filter = this.filter.trim();
    return filter.length >= MIN_FILTER_LENGTH ? filter : "";
  }

  get isFiltering() {
    return this.textFilter !== "" || this.onlyOverridden;
  }

  @cached
  get homes() {
    return settingHomes();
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
        .filterSettings(this.textFilter, {
          includeAllCategory: false,
          onlyOverridden: this.onlyOverridden,
        })
        .map((match) => ({ ...byKey.get(match.nameKey), ...match }));
    }

    return groups
      .map((group, index) => {
        const siteSettings = group.siteSettings.filter((setting) =>
          this.adminSiteSettingStore.isVisible(setting, this.textFilter)
        );
        return {
          ...group,
          siteSettings,
          subheadings: settingSubheadings(siteSettings, this.homes),
          firstInSection: group.section !== groups[index - 1]?.section,
          open: this.isFiltering
            ? !this.collapsed.has(group.nameKey)
            : this.expanded.has(group.nameKey),
        };
      })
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
        <BackButton
          class="admin-all-settings__back"
          @models={{array this.tab.section.id this.tab.item.id this.tab.tab.id}}
          @route="adminFeatures.item.tab"
          @translatedLabel={{i18n
            "admin.new_navigation.all_settings.back_to_tab"
            name=this.tab.item.name
          }}
        />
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
        {{#if (and this.isFiltering this.groups.length)}}
          <div class="admin-all-settings__bulk">
            <DButton
              class="btn-transparent btn-small admin-all-settings__expand-all"
              @action={{this.expandAll}}
              @icon="angles-down"
              @label="admin.new_navigation.all_settings.expand_all"
            />
            <DButton
              class="btn-transparent btn-small admin-all-settings__collapse-all"
              @action={{this.collapseAll}}
              @icon="angles-up"
              @label="admin.new_navigation.all_settings.collapse_all"
            />
          </div>
        {{/if}}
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
                {{#each group.subheadings key="key" as |subheading|}}
                  {{#if subheading.name}}
                    <h3
                      class="admin-all-settings__subheading"
                      data-subheading={{subheading.key}}
                    >{{subheading.name}}</h3>
                  {{/if}}
                  {{#each subheading.siteSettings as |setting|}}
                    <SiteSettingComponent @setting={{setting}} />
                  {{/each}}
                {{/each}}
              {{/if}}
            </div>
          {{else}}
            {{#unless this.loading}}
              <DEmptyState
                class="admin-all-settings__empty"
                @icon="magnifying-glass"
                @identifier="admin-all-settings-no-results"
                @title={{i18n "admin.site_settings.no_results"}}
              />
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
