import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { service } from "@ember/service";
import SiteSettingRow from "discourse/admin/components/site-setting";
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
      const [setting] = await this.adminSiteSettingStore.load({
        filter_names: [SETTING],
      });
      this.setting = setting;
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
