import AdminFeatureItemHeader from "discourse/admin/components/admin-feature-item-header";
import AdminFeatureTab from "discourse/admin/components/admin-feature-tab";
import { headerActionComponentForPlugin } from "discourse/lib/admin-plugin-header-actions";

export default <template>
  <div class="admin-feature-item" data-feature-id={{@model.item.id}}>
    <AdminFeatureItemHeader
      @breadcrumbs={{@model.breadcrumbs}}
      @headerActionComponent={{headerActionComponentForPlugin
        @model.item.plugin
      }}
      @item={{@model.item}}
      @takesTabActions={{true}}
    />

    {{#each (array @model) key="key" as |model|}}
      <AdminFeatureTab
        @item={{model.item}}
        @onChangeQueryParams={{@controller.changeTabQueryParams}}
        @openings={{@controller.openings}}
        @queryParams={{@controller.tabQueryParams}}
        @settings={{model.settings}}
        @tab={{model.tab}}
      />
    {{/each}}
  </div>
</template>
