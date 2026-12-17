import AdminRecentChanges from "discourse/admin/components/admin-recent-changes";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import DPageHeader from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";

export default <template>
  <DPageHeader
    @descriptionLabel={{i18n "admin.new_navigation.recent_changes.description"}}
    @hideTabs={{true}}
    @titleLabel={{i18n "admin.new_navigation.recent_changes.title"}}
  >
    <:breadcrumbs>
      <DBreadcrumbsItem @label={{i18n "admin_title"}} @path="/admin" />
      <DBreadcrumbsItem
        @label={{i18n "admin.new_navigation.recent_changes.title"}}
        @path="/admin/recent-changes"
      />
    </:breadcrumbs>
  </DPageHeader>
  <AdminRecentChanges />
</template>
