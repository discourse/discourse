import AdminFeatureSectionPage from "discourse/admin/components/admin-feature-section-page";
import AdminFeatureTabsPage from "discourse/admin/components/admin-feature-tabs-page";

export default <template>
  {{#if @model.page}}
    <AdminFeatureSectionPage @page={{@model.page}} />
  {{else if @model.item}}
    <AdminFeatureTabsPage
      @breadcrumbs={{@model.breadcrumbs}}
      @item={{@model.item}}
    />
  {{/if}}
</template>
