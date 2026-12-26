import Component from "@glimmer/component";
import { service } from "@ember/service";
import AdminHistory from "discourse/admin/components/admin-history";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import DPageHeader from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";

export default class AdminHistoryPage extends Component {
  @service adminFeaturesHistory;

  clearHistory = () => this.adminFeaturesHistory.clear();

  <template>
    <DPageHeader
      @collapseActionsOnMobile={{false}}
      @descriptionLabel={{i18n "admin.new_navigation.history.description"}}
      @hideTabs={{true}}
      @titleLabel={{i18n "admin.new_navigation.history.title"}}
    >
      <:breadcrumbs>
        <DBreadcrumbsItem @label={{i18n "admin_title"}} @path="/admin" />
        <DBreadcrumbsItem
          @label={{i18n "admin.new_navigation.history.title"}}
          @path="/admin/history"
        />
      </:breadcrumbs>
      <:actions as |actions|>
        <actions.Default
          class="admin-history__clear"
          @action={{this.clearHistory}}
          @icon="trash-can"
          @label="admin.new_navigation.history.clear"
        />
      </:actions>
    </DPageHeader>
    <AdminHistory />
  </template>
}
