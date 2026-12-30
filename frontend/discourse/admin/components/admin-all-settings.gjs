import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { LinkTo } from "@ember/routing";
import { cancel } from "@ember/runloop";
import { service } from "@ember/service";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import AdminSiteSettingsChangesBanner from "discourse/admin/components/admin-site-settings-changes-banner";
import AdminSiteSettingsFilterControls from "discourse/admin/components/admin-site-settings-filter-controls";
import AdminSiteSettingsList from "discourse/admin/components/admin-site-settings-list";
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
import discourseDebounce from "discourse/lib/debounce";
import DButton from "discourse/ui-kit/d-button";
import DEmptyState from "discourse/ui-kit/d-empty-state";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

// Spike: every site setting, grouped by the feature it lives in, under the
// feature page's tabs as subheadings, with legacy settings in one final
// Legacy group. Without a filter only the group headings render, and a
// group's settings render when it's opened; a filter (two characters or
// more) shows the groups with a match, open. The filter is kept in the URL
// (`@onChangeFilter`), so a filtered view can be shared.
const MIN_FILTER_LENGTH = 2;
const FILTER_DEBOUNCE_MS = 250;

export default class AdminAllSettings extends Component {
  @service adminSiteSettingStore;

  @tracked settings = null;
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
        this.args.onChangeFilter?.(this.filter);
      },
      FILTER_DEBOUNCE_MS
    );
  };

  toggle = (key, { currentTarget }) => {
    // Its title may be pinned, far below where the group starts.
    const group = currentTarget.closest(".admin-all-settings__group");
    if (
      group.getBoundingClientRect().top <
      currentTarget.getBoundingClientRect().top
    ) {
      group.scrollIntoView();
    }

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

  get groups() {
    let groups = groupAllSettings(this.settings, { names: this.tab?.names });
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
      .map((group) => {
        const siteSettings = group.siteSettings.filter((setting) =>
          this.adminSiteSettingStore.isVisible(setting, this.textFilter)
        );
        return {
          ...group,
          siteSettings,
          subheadings: settingSubheadings(siteSettings, this.homes),
          open: this.isFiltering
            ? !this.collapsed.has(group.nameKey)
            : this.expanded.has(group.nameKey),
        };
      })
      .filter((group) => group.siteSettings.length > 0);
  }

  // The groups under their section's heading, in the same order.
  get sections() {
    const sections = [];
    for (const group of this.groups) {
      if (!sections.length || sections.at(-1).name !== group.section) {
        sections.push({ name: group.section, groups: [] });
      }
      sections.at(-1).groups.push(group);
    }
    return sections;
  }

  @action
  async load() {
    const result = await ajax("/admin/site_settings.json");
    const settings = result.site_settings.map((s) => SiteSetting.create(s));
    this.adminSiteSettingStore.register(settings);
    this.settings = settings;
  }

  <template>
    <div class="admin-all-settings">
      {{#if this.tab}}
        <BackButton
          class="admin-all-settings__back"
          @models={{array this.tab.item.id this.tab.tab.id}}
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

      <AdminLoadedContent @load={{this.load}} @loaded={{this.settings}}>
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
        <section class="admin-all-settings__list form-horizontal settings">
          {{#each this.sections key="name" as |section|}}
            <div class="admin-all-settings__section">
              <h2 class="admin-all-settings__section-title">
                {{if
                  section.name
                  section.name
                  (i18n "admin.new_navigation.all_settings.outside_features")
                }}
              </h2>
              {{#each section.groups key="nameKey" as |group|}}
                <div
                  class="admin-all-settings__group {{if group.open '--open'}}"
                  data-group={{group.nameKey}}
                >
                  <h3 class="admin-all-settings__group-title">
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
                  </h3>
                  {{#if group.open}}
                    <AdminSiteSettingsList
                      @groups={{group.subheadings}}
                      @nested={{true}}
                    />
                  {{/if}}
                </div>
              {{/each}}
            </div>
          {{else}}
            <DEmptyState
              class="admin-all-settings__empty"
              @icon="magnifying-glass"
              @identifier="admin-all-settings-no-results"
              @title={{i18n "admin.site_settings.no_results"}}
            />
          {{/each}}
        </section>
      </AdminLoadedContent>
      <AdminSiteSettingsChangesBanner />
    </div>
  </template>
}
