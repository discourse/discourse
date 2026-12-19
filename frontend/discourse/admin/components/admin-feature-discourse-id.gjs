import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import DiscourseIdAdmin from "discourse/admin/components/admin-config-areas/discourse-id";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

/**
 * Login & authentication › Discourse ID in its feature tab: loads what today's
 * route loads and renders today's Discourse ID card.
 */
export default class AdminFeatureDiscourseId extends Component {
  @tracked config = null;
  @tracked loading = true;

  constructor() {
    super(...arguments);
    this.load();
  }

  async load() {
    try {
      this.config = await ajax(
        "/admin/config/login-and-authentication/discourse-id"
      );
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.loading = false;
    }
  }

  <template>
    <DConditionalLoadingSpinner @condition={{this.loading}}>
      {{#if this.config}}
        <DiscourseIdAdmin @model={{this.config}} />
      {{/if}}
    </DConditionalLoadingSpinner>
  </template>
}
