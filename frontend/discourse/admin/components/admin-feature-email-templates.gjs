import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminEmailTemplatesList from "discourse/admin/components/admin-email-templates-list";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";

/**
 * Today's email templates list (/admin/email/templates) in the Templates
 * tab of Email.
 */
export default class AdminFeatureEmailTemplates extends Component {
  @service store;

  @tracked templates = null;

  @action
  async load() {
    this.templates = await this.store.findAll("email-template");
  }

  <template>
    <AdminLoadedContent @load={{this.load}} @loaded={{this.templates}}>
      <AdminEmailTemplatesList @templates={{this.templates}} />
    </AdminLoadedContent>
  </template>
}
