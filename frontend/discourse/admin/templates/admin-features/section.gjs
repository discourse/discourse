import AdminFeatureHub from "discourse/admin/components/admin-feature-hub";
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
        @label={{@model.name}}
        @path="/admin/features/{{@model.id}}"
      />
    </:breadcrumbs>
  </DPageHeader>

  <div class="admin-features --section">
    {{#each (array @model) key="id" as |hub|}}
      <AdminFeatureHub @section={{hub}} />
    {{/each}}
  </div>
</template>
