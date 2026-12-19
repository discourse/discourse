import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { service } from "@ember/service";
import WebhooksList from "discourse/admin/components/admin-config-areas/webhooks-list";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

/**
 * Today's webhooks list (/admin/api/web_hooks) in the Webhooks feature tab.
 */
export default class AdminFeatureWebhooks extends Component {
  @service store;

  @tracked webhooks = null;

  constructor() {
    super(...arguments);
    this.#load();
  }

  get loading() {
    return this.webhooks === null;
  }

  async #load() {
    try {
      this.webhooks = await this.store.findAll("web-hook");
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <DPageSubheader
      @descriptionLabel={{i18n "admin.config.webhooks.header_description"}}
      @titleLabel={{i18n "admin.config.webhooks.title"}}
    >
      <:actions as |actions|>
        <actions.Primary
          class="admin-webhooks__add"
          @label="admin.web_hooks.add"
          @route="adminWebHookNew"
        />
      </:actions>
    </DPageSubheader>
    <DConditionalLoadingSpinner @condition={{this.loading}}>
      <WebhooksList @webhooks={{this.webhooks}} />
    </DConditionalLoadingSpinner>
  </template>
}
