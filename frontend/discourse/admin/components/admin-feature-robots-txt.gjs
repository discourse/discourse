import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import AdminRobotsTxtForm from "discourse/admin/components/admin-robots-txt-form";
import { ajax } from "discourse/lib/ajax";

/**
 * Tracking & SEO › Robots.txt in its feature tab: loads what today's route
 * loads.
 */
export default class AdminFeatureRobotsTxt extends Component {
  @tracked robots = null;

  @action
  async load() {
    this.robots = await ajax("/admin/customize/robots");
  }

  <template>
    <AdminLoadedContent @load={{this.load}} @loaded={{this.robots}}>
      <AdminRobotsTxtForm @model={{this.robots}} />
    </AdminLoadedContent>
  </template>
}
