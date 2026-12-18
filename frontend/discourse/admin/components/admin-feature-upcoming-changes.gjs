import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { schedule } from "@ember/runloop";
import { service } from "@ember/service";
import AdminConfigAreasUpcomingChanges from "discourse/admin/components/admin-config-areas/upcoming-changes";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

// Spike: Your site › Updates › Upcoming changes is today's Upcoming changes
// list. Its filters live in the URL (notifications and setting warnings
// link to it with changeNamesFilter).
export default class AdminFeatureUpcomingChanges extends Component {
  @service currentUser;

  @tracked upcomingChanges = null;
  @tracked changeNamesFilter = this.args.queryParams?.changeNamesFilter ?? "";

  constructor() {
    super(...arguments);
    // The sidebar already read it in this render.
    schedule("afterRender", () =>
      this.currentUser.set("has_new_upcoming_changes", false)
    );
    this.load();
  }

  async load() {
    try {
      const result = await ajax(
        "/admin/config/upcoming-changes?filter_statuses=experimental,alpha,beta,stable"
      );
      this.upcomingChanges = result.upcoming_changes;
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  clearChangeNamesFilter() {
    this.changeNamesFilter = "";
  }

  <template>
    <DConditionalLoadingSpinner @condition={{eq this.upcomingChanges null}}>
      <AdminConfigAreasUpcomingChanges
        @changeNamesFilter={{this.changeNamesFilter}}
        @onClearChangeNamesFilter={{this.clearChangeNamesFilter}}
        @upcomingChanges={{this.upcomingChanges}}
      />
    </DConditionalLoadingSpinner>
  </template>
}
