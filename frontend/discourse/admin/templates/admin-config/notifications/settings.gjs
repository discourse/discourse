import AdminAreaSettings from "discourse/admin/components/admin-area-settings";
import AdminPageBreadcrumbs from "discourse/admin/components/admin-page-breadcrumbs";
import DPageHeader from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";

export default <template>
  <DPageHeader
    @descriptionLabel={{i18n "admin.config.notifications.header_description"}}
    @hideTabs={{true}}
    @titleLabel={{i18n "admin.config.notifications.title"}}
  >
    <:breadcrumbs>
      <AdminPageBreadcrumbs
        @label={{i18n "admin.config.notifications.title"}}
        @path="/admin/config/notifications"
      />
    </:breadcrumbs>
  </DPageHeader>

  <div class="admin-config-page__main-area">
    <AdminAreaSettings
      @adminSettingsFilterChangedCallback={{@controller.adminSettingsFilterChangedCallback}}
      @area="notifications"
      @filter={{@controller.filter}}
      @path="/admin/config/notifications"
      @showBreadcrumb={{false}}
    />
  </div>
</template>
