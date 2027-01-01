import AdminFontsForm from "discourse/admin/components/admin-fonts-form";
import AdminPageBreadcrumbs from "discourse/admin/components/admin-page-breadcrumbs";
import DPageHeader from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";

export default <template>
  <div class="admin-config-page">
    <DPageHeader
      @hideTabs={{true}}
      @titleLabel={{i18n "admin.config.fonts.title"}}
    >
      <:breadcrumbs>
        <AdminPageBreadcrumbs
          @label={{i18n "admin.config.fonts.title"}}
          @path="/admin/config/fonts"
        />
      </:breadcrumbs>
    </DPageHeader>
    <div class="admin-config-area">
      <div class="admin-config-area__primary-content">
        <AdminFontsForm />
      </div>
    </div>
  </div>
</template>
