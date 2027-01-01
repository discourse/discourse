import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import AdminVersionStatus from "discourse/admin/components/admin-version-status";
import { ajax } from "discourse/lib/ajax";

export default class AdminWhatsNewVersion extends Component {
  @tracked version = null;

  constructor() {
    super(...arguments);
    this.#loadVersion();
  }

  async #loadVersion() {
    try {
      this.version = await ajax("/admin/version_check.json");
    } catch {
      // What's new still lists the features.
    }
  }

  <template>
    {{#if this.version}}
      <AdminConfigAreaCard
        class="admin-whats-new-version"
        @heading="admin.dashboard.version"
      >
        <:content>
          <AdminVersionStatus @version={{this.version}} />
        </:content>
      </AdminConfigAreaCard>
    {{/if}}
  </template>
}
