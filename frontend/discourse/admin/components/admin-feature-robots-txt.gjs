import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import AdminRobotsTxtForm from "discourse/admin/components/admin-robots-txt-form";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

/**
 * Tracking & SEO › Robots.txt in its feature tab: loads what today's route
 * loads.
 */
export default class AdminFeatureRobotsTxt extends Component {
  @tracked robots = null;
  @tracked loading = true;

  constructor() {
    super(...arguments);
    this.#load();
  }

  async #load() {
    try {
      this.robots = await ajax("/admin/customize/robots");
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.loading = false;
    }
  }

  <template>
    <DConditionalLoadingSpinner @condition={{this.loading}}>
      {{#if this.robots}}
        <AdminRobotsTxtForm @model={{this.robots}} />
      {{/if}}
    </DConditionalLoadingSpinner>
  </template>
}
