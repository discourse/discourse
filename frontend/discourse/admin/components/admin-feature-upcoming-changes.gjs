import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { schedule } from "@ember/runloop";
import { service } from "@ember/service";
import AdminConfigAreasUpcomingChanges from "discourse/admin/components/admin-config-areas/upcoming-changes";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

/**
 * Updates › Upcoming changes in its feature tab: loads what today's route
 * loads and marks the changes seen. The list's filters stay in the tab's URL
 * under today's names, so links with `changeNamesFilter` still filter it.
 */
export default class AdminFeatureUpcomingChanges extends Component {
  @service currentUser;

  @tracked upcomingChanges = null;
  @tracked loading = true;

  constructor() {
    super(...arguments);
    // the sidebar has already read it in this render
    schedule("afterRender", () =>
      this.currentUser.set("has_new_upcoming_changes", false)
    );
    this.#load();
  }

  get loaded() {
    return this.upcomingChanges !== null;
  }

  async #load() {
    try {
      const result = await ajax(
        "/admin/config/upcoming-changes?filter_statuses=experimental,alpha,beta,stable"
      );
      this.upcomingChanges = result.upcoming_changes;
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.loading = false;
    }
  }

  <template>
    <DConditionalLoadingSpinner @condition={{this.loading}}>
      {{#if this.loaded}}
        <AdminConfigAreasUpcomingChanges
          @changeNamesFilter={{@queryParams.changeNamesFilter}}
          @upcomingChanges={{this.upcomingChanges}}
        />
      {{/if}}
    </DConditionalLoadingSpinner>
  </template>
}
