import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import WebhooksList from "discourse/admin/components/admin-config-areas/webhooks-list";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";

// Spike: Webhooks is today's webhooks list, in the tab.
export default class AdminFeatureWebhooks extends Component {
  @service store;

  @tracked webhooks = null;

  @action
  async load() {
    this.webhooks = await this.store.findAll("web-hook");
  }

  <template>
    <DPageSubheader @hideActions={{not this.webhooks.content.length}}>
      <:actions as |actions|>
        <actions.Primary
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
