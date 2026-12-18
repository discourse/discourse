import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import DiscourseIdAdmin from "discourse/admin/components/admin-config-areas/discourse-id";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

// Spike: Login & security › Login & authentication › Discourse ID is today's
// Discourse ID card.
export default class AdminFeatureDiscourseId extends Component {
  @tracked config = null;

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
    }
  }

  <template>
    <DConditionalLoadingSpinner @condition={{eq this.config null}}>
      <DiscourseIdAdmin @model={{this.config}} />
    </DConditionalLoadingSpinner>
  </template>
}
