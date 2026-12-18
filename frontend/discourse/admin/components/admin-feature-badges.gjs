import Component from "@glimmer/component";
import { service } from "@ember/service";
import AdminBadgesIndex from "discourse/admin/components/admin-badges-index";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

const GROUPINGS_TAB = ["recognition", "badges", "groupings"];

// Spike: Recognition › Badges › Badges is today's badges page, in the tab.
// Group settings opens the Groupings tab instead of today's modal.
export default class AdminFeatureBadges extends Component {
  @service adminBadges;

  constructor() {
    super(...arguments);
    this.adminBadges.fetchBadges();
  }

  <template>
    <DConditionalLoadingSpinner
      @condition={{if this.adminBadges.badges false true}}
    >
      <div class="badges">
        <DPageSubheader @titleLabel={{i18n "admin.config.badges.title"}}>
          <:actions as |actions|>
            <actions.Primary
              class="new-badge"
              @icon="plus"
              @label="admin.badges.new"
              @route="adminBadges.show"
              @routeModels="new"
            />
            <actions.Default
              class="award-badge"
              @icon="upload"
              @label="admin.badges.mass_award.title"
              @route="adminBadges.award"
              @routeModels="new"
            />
            <actions.Default
              class="edit-groupings-btn"
              @icon="gear"
              @label="admin.badges.group_settings"
              @route="adminFeatures.item.tab"
              @routeModels={{GROUPINGS_TAB}}
            />
          </:actions>
        </DPageSubheader>
        <AdminBadgesIndex />
      </div>
    </DConditionalLoadingSpinner>
  </template>
}
