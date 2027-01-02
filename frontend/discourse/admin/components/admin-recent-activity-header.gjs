import Component from "@glimmer/component";
import { service } from "@ember/service";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import DNavItem from "discourse/ui-kit/d-nav-item";
import DPageHeader from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";

// Spike: Recent activity, one page with two tabs: the admin pages this staff
// member viewed lately (History) and the latest setting changes (admins
// only: they come from the staff action log). Home links to it.
export default class AdminRecentActivityHeader extends Component {
  @service adminFeaturesHistory;
  @service currentUser;

  clearHistory = () => this.adminFeaturesHistory.clear();

  <template>
    <DPageHeader
      @collapseActionsOnMobile={{false}}
      @descriptionLabel={{i18n
        "admin.new_navigation.recent_activity.description"
      }}
      @titleLabel={{i18n "admin.new_navigation.recent_activity.title"}}
    >
      <:breadcrumbs>
        <DBreadcrumbsItem @label={{i18n "admin_title"}} @path="/admin" />
        <DBreadcrumbsItem
          @label={{i18n "admin.new_navigation.recent_activity.title"}}
          @path="/admin/history"
        />
      </:breadcrumbs>
      <:actions as |actions|>
        {{#if @showClearHistory}}
          <actions.Default
            class="admin-history__clear"
            @action={{this.clearHistory}}
            @icon="trash-can"
            @label="admin.new_navigation.history.clear"
          />
        {{/if}}
      </:actions>
      <:tabs>
        <DNavItem
          @label="admin.new_navigation.recent_activity.views"
          @route="adminHistory"
        />
        {{#if this.currentUser.admin}}
          <DNavItem
            @label="admin.new_navigation.recent_activity.changes"
            @route="adminRecentChanges"
          />
        {{/if}}
      </:tabs>
    </DPageHeader>
  </template>
}
