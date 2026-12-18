import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import AdminRobotsTxtForm from "discourse/admin/components/admin-robots-txt-form";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

// Spike: Organize and publish › Tracking & SEO › Robots.txt is today's
// robots.txt editor.
export default class AdminFeatureRobotsTxt extends Component {
  @tracked robots = null;

  constructor() {
    super(...arguments);
    this.load();
  }

  async load() {
    try {
      this.robots = await ajax("/admin/customize/robots");
      this.args.onOverriddenChange?.(this.robots.overridden);
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <DConditionalLoadingSpinner @condition={{eq this.robots null}}>
      <AdminRobotsTxtForm
        @hideTitle={{true}}
        @model={{this.robots}}
        @onOverriddenChange={{@onOverriddenChange}}
      />
    </DConditionalLoadingSpinner>
  </template>
}
