import AdminAreaSettings from "discourse/admin/components/admin-area-settings";
import AdminPageBreadcrumbs from "discourse/admin/components/admin-page-breadcrumbs";
import DPageHeader from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";

export default <template>
  <DPageHeader
    @descriptionLabel={{i18n "admin.config.analytics.header_description"}}
    @hideTabs={{true}}
    @titleLabel={{i18n "admin.config.analytics.title"}}
  >
    <:breadcrumbs>
      <AdminPageBreadcrumbs
        @label={{i18n "admin.config.analytics.title"}}
        @path="/admin/config/analytics-and-seo"
      />
    </:breadcrumbs>
  </DPageHeader>

  <div class="admin-config-page__main-area">
    <AdminAreaSettings
      @adminSettingsFilterChangedCallback={{@controller.adminSettingsFilterChangedCallback}}
      @area="analytics"
      @filter={{@controller.filter}}
      @path="/admin/config/analytics-and-seo"
      @showBreadcrumb={{false}}
    />
  </div>
</template>
