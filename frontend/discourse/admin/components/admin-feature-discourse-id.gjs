import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DiscourseIdAdmin from "discourse/admin/components/admin-config-areas/discourse-id";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import { ajax } from "discourse/lib/ajax";

/**
 * Login & authentication › Discourse ID in its feature tab: loads what today's
 * route loads and renders today's Discourse ID card.
 */
export default class AdminFeatureDiscourseId extends Component {
  @tracked config = null;

  @action
  async load() {
    this.config = await ajax(
      "/admin/config/login-and-authentication/discourse-id"
    );
  }

  <template>
    <AdminLoadedContent @load={{this.load}} @loaded={{this.config}}>
      <DiscourseIdAdmin @model={{this.config}} />
    </AdminLoadedContent>
  </template>
}
