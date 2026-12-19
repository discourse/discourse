import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import AdminEmailServerSettings from "discourse/admin/components/admin-email-server-settings";
import EmailSettings from "discourse/admin/models/email-settings";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

/**
 * Email › Server in its feature tab: loads what today's route loads.
 */
export default class AdminFeatureEmailServerSettings extends Component {
  @tracked emailSettings = null;
  @tracked loading = true;

  constructor() {
    super(...arguments);
    this.#load();
  }

  async #load() {
    try {
      this.emailSettings = await EmailSettings.find();
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.loading = false;
    }
  }

  <template>
    <DConditionalLoadingSpinner @condition={{this.loading}}>
      <AdminEmailServerSettings @settings={{this.emailSettings.settings}} />
    </DConditionalLoadingSpinner>
  </template>
}
