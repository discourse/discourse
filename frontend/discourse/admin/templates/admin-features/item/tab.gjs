import AdminFeatureTab from "discourse/admin/components/admin-feature-tab";

export default <template>
  {{#each (array @model) key="key" as |model|}}
    <AdminFeatureTab
      @item={{model.item}}
      @settings={{model.settings}}
      @tab={{model.tab}}
    />
  {{/each}}
</template>
