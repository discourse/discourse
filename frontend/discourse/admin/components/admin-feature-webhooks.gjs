import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import WebhooksList from "discourse/admin/components/admin-config-areas/webhooks-list";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

/**
 * Today's webhooks list (/admin/api/web_hooks) in the Webhooks feature tab.
 */
export default class AdminFeatureWebhooks extends Component {
  @service store;

  @tracked webhooks = null;

  @action
  async load() {
    this.webhooks = await this.store.findAll("web-hook");
  }

  <template>
    <DPageSubheader
      @descriptionLabel={{i18n "admin.config.webhooks.header_description"}}
      @hideHeaderActions={{not this.webhooks.content.length}}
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
    <AdminLoadedContent @load={{this.load}} @loaded={{this.webhooks}}>
      <WebhooksList @webhooks={{this.webhooks}} />
    </AdminLoadedContent>
  </template>
}
