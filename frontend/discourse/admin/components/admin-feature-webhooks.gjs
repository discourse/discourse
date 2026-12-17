import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { service } from "@ember/service";
import WebhooksList from "discourse/admin/components/admin-config-areas/webhooks-list";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

// Spike: Developers › Webhooks is today's webhooks list, in the tab.
export default class AdminFeatureWebhooks extends Component {
  @service store;

  @tracked webhooks = null;

  constructor() {
    super(...arguments);
    this.load();
  }

  async load() {
    try {
      this.webhooks = await this.store.findAll("web-hook");
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <DPageSubheader @titleLabel={{i18n "admin.config.webhooks.title"}}>
      <:actions as |actions|>
        <actions.Primary
          @label="admin.web_hooks.add"
          @route="adminWebHooks.new"
        />
      </:actions>
    </DPageSubheader>
    <DConditionalLoadingSpinner @condition={{if this.webhooks false true}}>
      <WebhooksList @webhooks={{this.webhooks}} />
    </DConditionalLoadingSpinner>
  </template>
}
