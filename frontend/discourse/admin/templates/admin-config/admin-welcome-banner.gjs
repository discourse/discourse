import AdminPageBreadcrumbs from "discourse/admin/components/admin-page-breadcrumbs";
import AdminWelcomeBannerForm from "discourse/admin/components/admin-welcome-banner-form";
import DPageHeader from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";

export default <template>
  <div class="admin-config-page">
    <DPageHeader
      @descriptionLabel={{i18n
        "admin.config.welcome_banner.header_description"
      }}
      @hideTabs={{true}}
      @titleLabel={{i18n "admin.config.welcome_banner.title"}}
    >
      <:breadcrumbs>
        <AdminPageBreadcrumbs
          @label={{i18n "admin.config.welcome_banner.title"}}
          @path="/admin/config/welcome-banner"
        />
      </:breadcrumbs>
    </DPageHeader>
    <div class="admin-config-area">
      <div class="admin-config-area__primary-content">
        <AdminWelcomeBannerForm />
      </div>
    </div>
  </div>
</template>
