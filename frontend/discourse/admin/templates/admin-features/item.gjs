import AdminFeatureItemHeader from "discourse/admin/components/admin-feature-item-header";
import { headerActionComponentForPlugin } from "discourse/lib/admin-plugin-header-actions";

export default <template>
  <div class="admin-feature-item" data-feature-id={{@model.item.id}}>
    <AdminFeatureItemHeader
      @breadcrumbs={{@model.breadcrumbs}}
      @headerActionComponent={{headerActionComponentForPlugin
        @model.item.plugin
      }}
      @item={{@model.item}}
      @section={{@model.section}}
      @takesTabActions={{true}}
    />

    {{outlet}}
  </div>
</template>
