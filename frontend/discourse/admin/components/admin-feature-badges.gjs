import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminBadgeGroupings from "discourse/admin/components/admin-badge-groupings";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

// Spike: Recognition › Badges › Badges: the badges by grouping, each one
// edited in place.
export default class AdminFeatureBadges extends Component {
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
      <DPageSubheader @titleLabel={{i18n "admin.config.badges.title"}}>
        <:actions as |actions|>
          <actions.Default
            class="award-badge"
            @icon="upload"
            @label="admin.badges.mass_award.title"
            @route="adminBadges.award"
            @routeModels="new"
          />
        </:actions>
      </DPageSubheader>
      <AdminBadgeGroupings
        @badges={{this.adminBadges.badges}}
        @groupings={{this.adminBadges.badgeGroupings}}
        @onSaved={{this.updateGroupings}}
      />
    </DConditionalLoadingSpinner>
  </template>
}
