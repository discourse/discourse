import AdminFeatureSections from "discourse/admin/components/admin-feature-sections";

export default <template>
  {{#each (array @model.item) key="id" as |item|}}
    <AdminFeatureSections @item={{item}} @sections={{@model.page.sections}} />
  {{/each}}
</template>
