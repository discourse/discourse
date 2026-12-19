import AdminAreaSettings from "discourse/admin/components/admin-area-settings";
import AdminPageBreadcrumbs from "discourse/admin/components/admin-page-breadcrumbs";
import DPageHeader from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";

export default <template>
  <DPageHeader
    @descriptionLabel={{i18n "admin.config.developer.header_description"}}
    @hideTabs={{true}}
    @titleLabel={{i18n "admin.config.developer.title"}}
  >
    <:breadcrumbs>
      <AdminPageBreadcrumbs
        @label={{i18n "admin.config.developer.title"}}
        @path="/admin/config/developer"
      />
    </:breadcrumbs>
  </DPageHeader>

  <div class="admin-config-page__main-area">
    <AdminAreaSettings
      @adminSettingsFilterChangedCallback={{@controller.adminSettingsFilterChangedCallback}}
      @categories="developer"
      @filter={{@controller.filter}}
      @path="/admin/config/developer"
      @showBreadcrumb={{false}}
    />
  </div>
</template>
