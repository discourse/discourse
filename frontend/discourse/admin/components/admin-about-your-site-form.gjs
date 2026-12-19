import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { service } from "@ember/service";
import AdminConfigAreasAboutForm from "discourse/admin/components/admin-config-areas/about-form";
import SiteSetting from "discourse/admin/models/site-setting";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

// Spike: About your site's Community and Organization tabs are cards of
// today's About page form (`@cards`), saving through the same "Save N changes"
// banner as the other tabs.
export default class AdminAboutYourSiteForm extends Component {
  @service adminSiteSettingStore;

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
      const settings = result.site_settings.map((s) => SiteSetting.create(s));
      this.adminSiteSettingStore.register(settings);
      this.data = settings;
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <DConditionalLoadingSpinner @condition={{if this.data false true}}>
      <AdminConfigAreasAboutForm
        @cards={{@cards}}
        @data={{this.data}}
        @useChangeTracker={{true}}
      />
    </DConditionalLoadingSpinner>
  </template>
}
