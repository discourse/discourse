import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminEmailTemplatesList from "discourse/admin/components/admin-email-templates-list";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DiscourseURL, { applyQueryParams } from "discourse/lib/url";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

// Spike: Email › Templates is the email templates list, loading and
// filtering in the tab. Like the list's filter, "overridden only" is written
// straight to the URL.
export default class AdminFeatureEmailTemplates extends Component {
  @service router;
  @service store;

  @tracked templates = null;
  @tracked showOverriddenOnly = false;

  constructor() {
    super(...arguments);
    this.showOverriddenOnly = this.args.queryParams?.overridden === "true";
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
    DiscourseURL.replaceState(
      applyQueryParams(this.router.currentURL, {
        overridden: this.showOverriddenOnly && "true",
      })
    );
  }

  <template>
    <DConditionalLoadingSpinner @condition={{eq this.templates null}}>
      <AdminEmailTemplatesList
        @onToggleOverridden={{this.toggleOverridden}}
        @showOverriddenOnly={{this.showOverriddenOnly}}
        @templates={{this.templates}}
      />
    </DConditionalLoadingSpinner>
  </template>
}
