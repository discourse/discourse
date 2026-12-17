import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { service } from "@ember/service";
import AdminConfigAreasPlugins from "discourse/admin/components/admin-config-areas/plugins";
import AdminPlugin from "discourse/admin/models/admin-plugin";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

// Spike: Advanced › Plugins is today's installed plugins list.
export default class AdminFeaturePlugins extends Component {
  @service store;

  @tracked plugins = null;

  constructor() {
    super(...arguments);
    this.load();
  }

  async load() {
    try {
      const plugins = await this.store.findAll("plugin");
      this.plugins = plugins.content.map((plugin) =>
        AdminPlugin.create(plugin)
      );
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <DConditionalLoadingSpinner @condition={{eq this.plugins null}}>
      <AdminConfigAreasPlugins @plugins={{this.plugins}} />
    </DConditionalLoadingSpinner>
  </template>
}
