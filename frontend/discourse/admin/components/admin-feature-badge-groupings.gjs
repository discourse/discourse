import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminBadgeGroupings from "discourse/admin/components/admin-badge-groupings";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

// Spike: Recognition › Badges › Groupings replaces today's groupings modal.
export default class AdminFeatureBadgeGroupings extends Component {
  @service adminBadges;

  constructor() {
    super(...arguments);
    this.adminBadges.fetchBadges();
  }

  @action
  updateGroupings(groupings) {
    this.adminBadges.badgeGroupings = groupings;
  }

  <template>
    <DConditionalLoadingSpinner
      @condition={{if this.adminBadges.badges false true}}
    >
      <AdminBadgeGroupings
        @badges={{this.adminBadges.badges}}
        @groupings={{this.adminBadges.badgeGroupings}}
        @onSaved={{this.updateGroupings}}
      />
    </DConditionalLoadingSpinner>
  </template>
}
