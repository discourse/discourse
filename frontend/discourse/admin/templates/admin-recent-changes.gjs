import AdminRecentChanges from "discourse/admin/components/admin-recent-changes";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import DPageHeader from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";

export default <template>
  <DPageHeader
    @descriptionLabel="Site setting changes from the staff action log. Revert writes the previous value back and logs it."
    @hideTabs={{true}}
    @titleLabel="Recent changes"
  >
    <:breadcrumbs>
      <DBreadcrumbsItem @label={{i18n "admin_title"}} @path="/admin" />
      <DBreadcrumbsItem @label="Recent changes" @path="/admin/recent-changes" />
    </:breadcrumbs>
  </DPageHeader>
  <AdminRecentChanges />
</template>
