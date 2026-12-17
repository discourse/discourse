import AdminHistory from "discourse/admin/components/admin-history";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import DPageHeader from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";

export default <template>
  <DPageHeader
    @descriptionLabel="Admin pages you opened in the last 30 days. Only you can see this."
    @hideTabs={{true}}
    @titleLabel="History"
  >
    <:breadcrumbs>
      <DBreadcrumbsItem @label={{i18n "admin_title"}} @path="/admin" />
      <DBreadcrumbsItem @label="History" @path="/admin/history" />
    </:breadcrumbs>
  </DPageHeader>
  <AdminHistory />
</template>
