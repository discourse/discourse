import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { service } from "@ember/service";
import SiteSettingRow from "discourse/admin/components/site-setting";
import SiteSetting from "discourse/admin/models/site-setting";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";

const SETTING = "ai_sentiment_model_configs";

// The dedicated classification endpoints (a schema setting with its own
// editor) are edited here, next to the backend that uses them.
export default class AiSentimentEndpointsSetting extends Component {
  @service adminSiteSettingStore;

  @tracked setting;

  constructor() {
    super(...arguments);
    this.#load();
  }

  async #load() {
    try {
      const result = await ajax("/admin/config/site_settings.json", {
        data: { filter_names: [SETTING] },
      });
      const settings = result.site_settings.map((s) => SiteSetting.create(s));
      this.adminSiteSettingStore.register(settings);
      this.setting = settings[0];
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <div class="ai-feature-editor__dedicated-setting">
      {{#if this.setting}}
        <SiteSettingRow @setting={{this.setting}} />
      {{/if}}
    </div>
  </template>
}
