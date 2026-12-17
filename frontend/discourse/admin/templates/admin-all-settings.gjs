import AdminAllSettings from "discourse/admin/components/admin-all-settings";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import DPageHeader from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";

export default <template>
  <DPageHeader
    @descriptionLabel="Every site setting, grouped by where it lives."
    @hideTabs={{true}}
    @titleLabel="All settings"
  >
    <:breadcrumbs>
      <DBreadcrumbsItem @label={{i18n "admin_title"}} @path="/admin" />
      <DBreadcrumbsItem @label="All settings" @path="/admin/all-settings" />
    </:breadcrumbs>
    <:actions as |actions|>
      <actions.Default
        @route="adminSiteSettingsCategory"
        @routeModels="all_results"
        @translatedLabel="Classic view"
      />
    </:actions>
  </DPageHeader>
  <AdminAllSettings />
</template>
