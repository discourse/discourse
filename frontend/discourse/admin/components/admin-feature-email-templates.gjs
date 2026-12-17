import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminEmailTemplatesList from "discourse/admin/components/admin-email-templates-list";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

// Spike: Email › Templates is today's email templates list, loading and
// filtering in the tab.
export default class AdminFeatureEmailTemplates extends Component {
  @service store;

  @tracked templates = null;
  @tracked showOverriddenOnly = false;

  constructor() {
    super(...arguments);
    this.load();
  }

  async load() {
    try {
      this.templates = await this.store.findAll("email-template");
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  toggleOverridden() {
    this.showOverriddenOnly = !this.showOverriddenOnly;
  }

  <template>
    <DConditionalLoadingSpinner @condition={{if this.templates false true}}>
      <AdminEmailTemplatesList
        @onToggleOverridden={{this.toggleOverridden}}
        @showOverriddenOnly={{this.showOverriddenOnly}}
        @templates={{this.templates}}
      />
    </DConditionalLoadingSpinner>
  </template>
}
