import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { schedule } from "@ember/runloop";
import { service } from "@ember/service";
import AdminConfigAreasUpcomingChanges from "discourse/admin/components/admin-config-areas/upcoming-changes";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import { ajax } from "discourse/lib/ajax";

// Spike: Updates › Upcoming changes is today's Upcoming changes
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
  }

  @action
  async load() {
    const result = await ajax(
      "/admin/config/upcoming-changes?filter_statuses=experimental,alpha,beta,stable"
    );
    this.upcomingChanges = result.upcoming_changes;
  }

  @action
  clearChangeNamesFilter() {
    this.changeNamesFilter = "";
  }

  <template>
    <AdminLoadedContent @load={{this.load}} @loaded={{this.upcomingChanges}}>
      <AdminConfigAreasUpcomingChanges
        @changeNamesFilter={{this.changeNamesFilter}}
        @onClearChangeNamesFilter={{this.clearChangeNamesFilter}}
        @upcomingChanges={{this.upcomingChanges}}
      />
    </AdminLoadedContent>
  </template>
}
