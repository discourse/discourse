import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminBadgeGroupings from "discourse/admin/components/admin-badge-groupings";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";

// Spike: Badges › Badges: the badges by grouping, each one
// edited in place.
export default class AdminFeatureBadges extends Component {
  @service adminBadges;

  @action
  updateGroupings(groupings) {
    this.adminBadges.badgeGroupings = groupings;
  }

  <template>
    <AdminLoadedContent
      @load={{this.adminBadges.loadBadges}}
      @loaded={{this.adminBadges.badges}}
    >
      <DPageSubheader>
        <:actions as |actions|>
          <actions.Default
            class="award-badge"
            @icon="upload"
            @label="admin.badges.mass_award.title"
            @route="adminBadgeAward"
            @routeModels="new"
          />
        </:actions>
      </DPageSubheader>
      <AdminBadgeGroupings
        @badges={{this.adminBadges.badges}}
        @groupings={{this.adminBadges.badgeGroupings}}
        @onSaved={{this.updateGroupings}}
      />
    </AdminLoadedContent>
  </template>
}
