import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import AdminConfigAreasAboutForm from "discourse/admin/components/admin-config-areas/about-form";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

// Spike: About your site › General is today's About page form, in the tab.
export default class AdminAboutYourSiteForm extends Component {
  @tracked data = null;

  constructor() {
    super(...arguments);
    this.load();
  }

  async load() {
    try {
      const result = await ajax("/admin/config/site_settings.json", {
        data: { filter_area: "about" },
      });
      this.data = result.site_settings;
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <DConditionalLoadingSpinner @condition={{if this.data false true}}>
      <AdminConfigAreasAboutForm @data={{this.data}} />
    </DConditionalLoadingSpinner>
  </template>
}
