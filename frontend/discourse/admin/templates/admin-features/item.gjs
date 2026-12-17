import AdminFeatureFavorite from "discourse/admin/components/admin-feature-favorite";
import AdminFeatureModeratorBadge from "discourse/admin/components/admin-feature-moderator-badge";
import AdminFeatureToggle from "discourse/admin/components/admin-feature-toggle";
import { opensElsewhere } from "discourse/admin/lib/admin-ia-destination";
import { toggleSettingFor } from "discourse/admin/lib/admin-ia-toggles";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import DNavItem from "discourse/ui-kit/d-nav-item";
import DPageHeader from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";

function firstModel(tab) {
  return tab.routeModels?.[0];
}

// A feature that is one page has no tabs to pick from.
function singlePage(tabs) {
  return (tabs ?? []).length < 2;
}

export default <template>
  <div class="admin-feature-item" data-feature-id={{@model.item.id}}>
    <DPageHeader
      @descriptionLabel={{@model.item.description}}
      @hideTabs={{singlePage @model.item.tabs}}
      @titleLabel={{@model.item.name}}
    >
      <:breadcrumbs>
        <DBreadcrumbsItem @label={{i18n "admin_title"}} @path="/admin" />
        <DBreadcrumbsItem
          @label={{i18n "admin.new_navigation.features.breadcrumb"}}
          @path="/admin/features"
        />
        <DBreadcrumbsItem
          @label={{@model.section.name}}
          @path="/admin/features/{{@model.section.id}}"
        />
        <DBreadcrumbsItem
          @label={{@model.item.name}}
          @path="/admin/features/{{@model.section.id}}/{{@model.item.id}}"
        />
      </:breadcrumbs>
      <:actions as |actions|>
        <AdminFeatureModeratorBadge @item={{@model.item}} />
        <AdminFeatureFavorite @actions={{actions}} />
        <AdminFeatureToggle
          @name={{@model.item.name}}
          @setting={{toggleSettingFor @model.item.id}}
        />
      </:actions>
      <:tabs>
        {{#each @model.item.tabs as |tab|}}
          {{#if (opensElsewhere @model.item tab)}}
            <DNavItem
              class="admin-feature-item__tab --elsewhere"
              data-tab-id={{tab.id}}
              @i18nLabel={{tab.name}}
              @path={{tab.href}}
              @route={{tab.route}}
              @routeParam={{firstModel tab}}
            />
          {{else}}
            <DNavItem
              class="admin-feature-item__tab"
              data-tab-id={{tab.id}}
              @i18nLabel={{tab.name}}
              @route="adminFeatures.item.tab"
              @routeParam={{tab.id}}
            />
          {{/if}}
        {{/each}}
      </:tabs>
    </DPageHeader>

    {{outlet}}
  </div>
</template>
