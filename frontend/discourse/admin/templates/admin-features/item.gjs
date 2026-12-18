import AdminFeatureItemHeader from "discourse/admin/components/admin-feature-item-header";

export default <template>
  <div class="admin-feature-item" data-feature-id={{@model.item.id}}>
    <AdminFeatureItemHeader
      @breadcrumbs={{@model.breadcrumbs}}
      @item={{@model.item}}
    />

    {{outlet}}
  </div>
</template>
