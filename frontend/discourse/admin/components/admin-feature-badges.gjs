import Component from "@glimmer/component";
import { service } from "@ember/service";
import AdminBadgesList from "discourse/admin/components/admin-badges-list";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

/**
 * Today's badges list (/admin/badges) in the Badges feature tab.
 */
export default class AdminFeatureBadges extends Component {
  @service adminBadges;

  constructor() {
    super(...arguments);
    this.adminBadges.fetchBadges();
  }

  get loading() {
    return !this.adminBadges.badges;
  }

  <template>
    <DPageSubheader
      @descriptionLabel={{i18n "admin.config.badges.header_description"}}
      @titleLabel={{i18n "admin.config.badges.title"}}
    >
      <:actions as |actions|>
        <actions.Primary
          class="new-badge"
          @icon="plus"
          @label="admin.badges.new"
          @route="adminBadge"
          @routeModels="new"
        />
        <actions.Default
          class="award-badge"
          @icon="upload"
          @label="admin.badges.mass_award.title"
          @route="adminBadgeAward"
          @routeModels="new"
        />
      </:actions>
    </DPageSubheader>
    <DConditionalLoadingSpinner @condition={{this.loading}}>
      <div class="badges">
        <AdminBadgesList @badges={{this.adminBadges.badges}} />
      </div>
    </DConditionalLoadingSpinner>
  </template>
}
