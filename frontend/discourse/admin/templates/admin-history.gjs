import AdminHistory from "discourse/admin/components/admin-history";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import DPageHeader from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";

export default <template>
  <DPageHeader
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
  </DPageHeader>
  <AdminHistory />
</template>
