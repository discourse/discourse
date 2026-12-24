import AdminFeatureFavorite from "discourse/admin/components/admin-feature-favorite";
import AdminFeatureSectionGrid from "discourse/admin/components/admin-feature-section-grid";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import DPageHeader from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";

export default <template>
  <DPageHeader
    @descriptionLabel={{@model.description}}
    @hideTabs={{true}}
    @iconActionsOnMobile={{true}}
    @titleLabel={{@model.name}}
  >
    <:breadcrumbs>
      <DBreadcrumbsItem @label={{i18n "admin_title"}} @path="/admin" />
      {{#each @model.breadcrumbs as |crumb|}}
        <DBreadcrumbsItem @label={{crumb.label}} @path={{crumb.path}} />
      {{/each}}
    </:breadcrumbs>
    <:actions as |actions|>
      <AdminFeatureFavorite @actions={{actions}} />
    </:actions>
  </DPageHeader>

  <div class="admin-feature-list --section">
    <AdminFeatureSectionGrid @items={{@model.items}} @sectionId={{@model.id}} />
  </div>
</template>
