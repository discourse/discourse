import AdminPageBreadcrumbs from "discourse/admin/components/admin-page-breadcrumbs";
import DNavItem from "discourse/ui-kit/d-nav-item";
import DPageHeader from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";

export default <template>
  <DPageHeader
    @descriptionLabel={{i18n
      "admin.config.email_appearance.header_description"
    }}
    @shouldDisplay={{true}}
    @titleLabel={{i18n "admin.config.email_appearance.title"}}
  >
    <:breadcrumbs>
      <AdminPageBreadcrumbs
        @label={{i18n "admin.customize.email_style.heading"}}
        @path="/admin/customize/email_style"
        @route="adminCustomizeEmailStyle"
      />
    </:breadcrumbs>
    <:tabs>
      <DNavItem
        @label="admin.customize.email_style.html"
        @route="adminCustomizeEmailStyle.edit"
        @routeParam="html"
      />
      <DNavItem
        @label="admin.customize.email_style.css"
        @route="adminCustomizeEmailStyle.edit"
        @routeParam="css"
      />
    </:tabs>
  </DPageHeader>

  <div class="admin-container">
    {{outlet}}
  </div>
</template>
