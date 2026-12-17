import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { service } from "@ember/service";
import AdminFilteredSiteSettings from "discourse/admin/components/admin-filtered-site-settings";
import AdminSiteSettingsChangesBanner from "discourse/admin/components/admin-site-settings-changes-banner";
import {
  groupAllSettings,
  LEVELS,
} from "discourse/admin/lib/admin-ia-all-settings";
import SiteSetting from "discourse/admin/models/site-setting";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import ComboBox from "discourse/select-kit/components/combo-box";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

// Spike: every site setting, grouped by its home in the new IA, with a level
// filter. Legacy settings stay out of the way unless changed or asked for.
export default class AdminAllSettings extends Component {
  @service adminSiteSettingStore;

  @tracked level = "all";
  @tracked settings = [];
  @tracked loading = true;

  setLevel = (level) => (this.level = level);

  ignore = () => {};

  constructor() {
    super(...arguments);
    this.load();
  }

  get grouped() {
    return groupAllSettings(this.settings, this.level);
  }

  <template>
    <div class="admin-all-settings">
      <div class="admin-all-settings__levels">
        <ComboBox
          class="admin-all-settings__level"
          @content={{LEVELS}}
          @onChange={{this.setLevel}}
          @value={{this.level}}
        />
        {{#if this.grouped.hiddenLegacy}}
          <span class="admin-all-settings__hidden">
            {{this.grouped.hiddenLegacy}}
            unchanged legacy settings are hidden. Pick "Legacy" to see them.
          </span>
        {{/if}}
      </div>

      <DConditionalLoadingSpinner @condition={{this.loading}}>
        <div class="content-body admin-detail admin-all-settings__list">
          {{! re-create the list when the level changes, so its filter sees the new groups }}
          {{#each (array this.level) key="@identity"}}
            <AdminFilteredSiteSettings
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
