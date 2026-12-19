import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminEmailTemplatesList from "discourse/admin/components/admin-email-templates-list";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DiscourseURL, { applyQueryParams } from "discourse/lib/url";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

/**
 * Today's email templates list (/admin/email/templates) in the Templates
 * tab of Email. As on today's page, "overridden only" is written straight
 * to the URL.
 */
export default class AdminFeatureEmailTemplates extends Component {
  @service router;
  @service store;

  @tracked templates = null;
  @tracked showOverriddenOnly = false;

  constructor() {
    super(...arguments);
    this.showOverriddenOnly =
      this.router.currentRoute?.queryParams?.overridden === "true";
    this.#load();
  }

  get loading() {
    return this.templates === null;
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

  async #load() {
    try {
      this.templates = await this.store.findAll("email-template");
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <DConditionalLoadingSpinner @condition={{this.loading}}>
      <AdminEmailTemplatesList
        @onToggleOverridden={{this.toggleOverridden}}
        @showOverriddenOnly={{this.showOverriddenOnly}}
        @templates={{this.templates}}
      />
    </DConditionalLoadingSpinner>
  </template>
}
