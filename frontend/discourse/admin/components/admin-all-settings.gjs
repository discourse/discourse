import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import AdminFilteredSiteSettings from "discourse/admin/components/admin-filtered-site-settings";
import AdminSiteSettingsChangesBanner from "discourse/admin/components/admin-site-settings-changes-banner";
import {
  groupAllSettings,
  levelOptions,
  tabFilter,
} from "discourse/admin/lib/admin-ia-all-settings";
import SiteSetting from "discourse/admin/models/site-setting";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import getURL from "discourse/lib/get-url";
import ComboBox from "discourse/select-kit/components/combo-box";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

// Spike: every site setting, grouped by its home in the new IA, with a level
// filter. Legacy settings stay out of the way unless changed or asked for.
export default class AdminAllSettings extends Component {
  @service adminSiteSettingStore;

  @tracked level = "all";
  @tracked settings = [];
  @tracked loading = true;

  levels = levelOptions();

  setLevel = (level) => (this.level = level);

  ignore = () => {};

  constructor() {
    super(...arguments);
    this.load();
  }

  get tab() {
    return tabFilter(this.args.tab);
  }

  get listKey() {
    return `${this.level}|${this.args.tab ?? ""}`;
  }

  get grouped() {
    return groupAllSettings(this.settings, this.level, this.tab?.names);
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
      <div class="admin-all-settings__levels">
        <ComboBox
          class="admin-all-settings__level"
          @content={{this.levels}}
          @onChange={{this.setLevel}}
          @value={{this.level}}
        />
        {{#if this.grouped.hiddenLegacy}}
          <span class="admin-all-settings__hidden">
            {{i18n
              "admin.new_navigation.all_settings.hidden_legacy"
              count=this.grouped.hiddenLegacy
            }}
          </span>
        {{/if}}
      </div>

      <DConditionalLoadingSpinner @condition={{this.loading}}>
        <div class="content-body admin-detail admin-all-settings__list">
          {{! re-create the list when the groups change, so its filter sees them }}
          {{#each (array this.listKey) key="@identity"}}
            <AdminFilteredSiteSettings
              @initialFilter={{@initialFilter}}
              @onFilterChanged={{this.ignore}}
              @settings={{this.grouped.groups}}
            />
          {{/each}}
        </div>
      </DConditionalLoadingSpinner>
      <AdminSiteSettingsChangesBanner />
    </div>
  </template>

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
}
