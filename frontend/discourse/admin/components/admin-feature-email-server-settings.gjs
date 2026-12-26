import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import AdminEmailServerSettings from "discourse/admin/components/admin-email-server-settings";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import EmailSettings from "discourse/admin/models/email-settings";

/**
 * Email › Server in its feature tab: loads what today's route loads.
 */
export default class AdminFeatureEmailServerSettings extends Component {
  @tracked emailSettings = null;

  @action
  async load() {
    this.emailSettings = await EmailSettings.find();
  }

  <template>
    <AdminLoadedContent @load={{this.load}} @loaded={{this.emailSettings}}>
      <AdminEmailServerSettings @settings={{this.emailSettings.settings}} />
    </AdminLoadedContent>
  </template>
}
