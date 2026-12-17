import AdminAllSettings from "discourse/admin/components/admin-all-settings";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import DPageHeader from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";

export default <template>
  <DPageHeader
    @descriptionLabel={{i18n "admin.new_navigation.all_settings.description"}}
    @hideTabs={{true}}
    @titleLabel={{i18n "admin.new_navigation.all_settings.title"}}
  >
    <:breadcrumbs>
      <DBreadcrumbsItem @label={{i18n "admin_title"}} @path="/admin" />
      {{#each @controller.featureBreadcrumbs as |crumb|}}
        <DBreadcrumbsItem @label={{crumb.label}} @path={{crumb.path}} />
      {{/each}}
      <DBreadcrumbsItem
        @label={{i18n "admin.new_navigation.all_settings.title"}}
        @path="/admin/all-settings"
      />
    </:breadcrumbs>
    <:actions as |actions|>
      <actions.Default
        @label="admin.new_navigation.all_settings.classic_view"
        @route="adminSiteSettingsCategory"
        @routeModels="all_results"
      />
    </:actions>
  </DPageHeader>
  <AdminAllSettings
    @initialFilter={{@controller.filter}}
    @tab={{@controller.tab}}
  />
</template>
