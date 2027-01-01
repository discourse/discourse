import AdminPageBreadcrumbs from "discourse/admin/components/admin-page-breadcrumbs";
import DPageHeader from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";

export default <template>
  {{#if @controller.showHeader}}
    <DPageHeader
      @descriptionLabel={{i18n "admin.config.reports.header_description"}}
      @learnMoreUrl="https://meta.discourse.org/t/-/240233"
      @titleLabel={{i18n "admin.config.reports.title"}}
    >
      <:breadcrumbs>
        <AdminPageBreadcrumbs
          @label={{i18n "admin.config.reports.title"}}
          @path="/admin/reports"
          @route="adminReports"
        />
      </:breadcrumbs>
    </DPageHeader>
  {{/if}}

  <div class="admin-container admin-config-page__main-area">
    {{outlet}}
  </div>
</template>
