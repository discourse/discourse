import AdminFeatureTab from "discourse/admin/components/admin-feature-tab";

export default <template>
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
</template>
