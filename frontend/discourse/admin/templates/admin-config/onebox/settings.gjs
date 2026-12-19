import AdminAreaSettings from "discourse/admin/components/admin-area-settings";
import AdminPageBreadcrumbs from "discourse/admin/components/admin-page-breadcrumbs";
import DPageHeader from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";

export default <template>
  <DPageHeader
    @descriptionLabel={{i18n "admin.config.onebox.header_description"}}
    @hideTabs={{true}}
    @titleLabel={{i18n "admin.config.onebox.title"}}
  >
    <:breadcrumbs>
      <AdminPageBreadcrumbs
        @label={{i18n "admin.config.onebox.title"}}
        @path="/admin/config/onebox"
      />
    </:breadcrumbs>
  </DPageHeader>

  <div class="admin-config-page__main-area">
    <AdminAreaSettings
      @adminSettingsFilterChangedCallback={{@controller.adminSettingsFilterChangedCallback}}
      @categories="onebox"
      @filter={{@controller.filter}}
      @path="/admin/config/onebox"
      @showBreadcrumb={{false}}
    />
  </div>
</template>
