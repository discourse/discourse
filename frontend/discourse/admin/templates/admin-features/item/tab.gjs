import AdminFeatureSections from "discourse/admin/components/admin-feature-sections";
import AdminFeatureTab from "discourse/admin/components/admin-feature-tab";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";

export default <template>
  {{#each (array @model) key="key" as |model|}}
    {{#if model.sections}}
      <AdminFeatureSections
        @item={{model.item}}
        @onChangeQueryParams={{@controller.changeTabQueryParams}}
        @queryParams={{@controller.tabQueryParams}}
        @sections={{model.sections}}
      />
    {{else if model.tab}}
      {{#if model.crumb}}
        <DBreadcrumbsItem @label={{model.tab.name}} @path={{model.crumb}} />
      {{/if}}
      <AdminFeatureTab
        @item={{model.item}}
        @onChangeQueryParams={{@controller.changeTabQueryParams}}
        @pageName={{model.pageName}}
        @queryParams={{@controller.tabQueryParams}}
        @tab={{model.tab}}
      />
    {{/if}}
  {{/each}}
</template>
