import AdminExplore from "discourse/admin/components/admin-explore";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import DPageHeader from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";

export default <template>
  <DPageHeader
    @descriptionLabel={{i18n "admin.new_navigation.explore_page.description"}}
    @hideTabs={{true}}
    @titleLabel={{i18n "admin.new_navigation.explore_page.title"}}
  >
    <:breadcrumbs>
      <DBreadcrumbsItem @label={{i18n "admin_title"}} @path="/admin" />
      <DBreadcrumbsItem
        @label={{i18n "admin.new_navigation.explore_page.title"}}
        @path="/admin/explore"
      />
    </:breadcrumbs>
  </DPageHeader>
  <AdminExplore />
</template>
