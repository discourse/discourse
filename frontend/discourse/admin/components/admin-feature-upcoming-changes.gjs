import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { schedule } from "@ember/runloop";
import { service } from "@ember/service";
import AdminConfigAreasUpcomingChanges from "discourse/admin/components/admin-config-areas/upcoming-changes";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import { ajax } from "discourse/lib/ajax";

/**
 * Updates › Upcoming changes in its feature tab: loads what today's route
 * loads and marks the changes seen. The list's filters stay in the tab's URL
 * under today's names, so links with `changeNamesFilter` still filter it.
 */
export default class AdminFeatureUpcomingChanges extends Component {
  @service currentUser;

  @tracked upcomingChanges = null;

  constructor() {
    super(...arguments);
    // the sidebar has already read it in this render
    schedule("afterRender", () =>
      this.currentUser.set("has_new_upcoming_changes", false)
    );
  }

  @action
  async load() {
    const result = await ajax(
      "/admin/config/upcoming-changes?filter_statuses=experimental,alpha,beta,stable"
    );
    this.upcomingChanges = result.upcoming_changes;
  }

  <template>
    <AdminLoadedContent @load={{this.load}} @loaded={{this.upcomingChanges}}>
      <AdminConfigAreasUpcomingChanges
        @changeNamesFilter={{@queryParams.changeNamesFilter}}
        @upcomingChanges={{this.upcomingChanges}}
      />
    </AdminLoadedContent>
  </template>
}
