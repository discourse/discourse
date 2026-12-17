import AdminFeatureGrid from "discourse/admin/components/admin-feature-grid";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import DPageHeader from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";

export default <template>
  <DPageHeader
    @descriptionLabel={{@model.description}}
    @hideTabs={{true}}
    @titleLabel={{@model.name}}
  >
    <:breadcrumbs>
      <DBreadcrumbsItem @label={{i18n "admin_title"}} @path="/admin" />
      <DBreadcrumbsItem
        @label={{i18n "admin.new_navigation.features.breadcrumb"}}
        @path="/admin/features"
      />
      <DBreadcrumbsItem
        @label={{@model.name}}
        @path="/admin/features/{{@model.id}}"
      />
    </:breadcrumbs>
  </DPageHeader>

  <div class="admin-features --section">
    <AdminFeatureGrid @items={{@model.items}} @sectionId={{@model.id}} />
  </div>
</template>
