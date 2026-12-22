import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminEmailTemplatesList from "discourse/admin/components/admin-email-templates-list";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import DiscourseURL, { applyQueryParams } from "discourse/lib/url";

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

  @action
  async load() {
    this.templates = await this.store.findAll("email-template");
  }

  <template>
    <AdminLoadedContent @load={{this.load}} @loaded={{this.templates}}>
      <AdminEmailTemplatesList
        @onToggleOverridden={{this.toggleOverridden}}
        @showOverriddenOnly={{this.showOverriddenOnly}}
        @templates={{this.templates}}
      />
    </AdminLoadedContent>
  </template>
}
