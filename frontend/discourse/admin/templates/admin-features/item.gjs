import AdminFeatureFavorite from "discourse/admin/components/admin-feature-favorite";
import AdminFeatureModeratorBadge from "discourse/admin/components/admin-feature-moderator-badge";
import AdminFeatureStatusBar from "discourse/admin/components/admin-feature-status-bar";
import AdminFeatureTabs from "discourse/admin/components/admin-feature-tabs";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import DPageHeader from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";

export default <template>
  <div
    class="admin-feature-item"
    data-feature-id={{@model.item.id}}
    data-feature-shape={{@model.page.shape}}
  >
    <DPageHeader
      @descriptionLabel={{@model.item.description}}
      @hideTabs={{not @model.hasTabs}}
      @showDrawer={{@model.hasSwitch}}
      @titleLabel={{@model.item.name}}
    >
      <:breadcrumbs>
        <DBreadcrumbsItem @label={{i18n "admin_title"}} @path="/admin" />
        {{#each @model.breadcrumbs as |crumb|}}
          <DBreadcrumbsItem @label={{crumb.label}} @path={{crumb.path}} />
        {{/each}}
      </:breadcrumbs>
      <:actions as |actions|>
        <AdminFeatureModeratorBadge @item={{@model.item}} />
        <AdminFeatureFavorite @actions={{actions}} />
      </:actions>
      <:drawer>
        {{#each (array @model.item) key="id" as |item|}}
          <AdminFeatureStatusBar @item={{item}} />
        {{/each}}
      </:drawer>
      <:tabs>
        {{#each (array @model.item) key="id" as |item|}}
          <AdminFeatureTabs @item={{item}} @page={{@model.page}} />
        {{/each}}
      </:tabs>
    </DPageHeader>

    {{outlet}}
  </div>
</template>
