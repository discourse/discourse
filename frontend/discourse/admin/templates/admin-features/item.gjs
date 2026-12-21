import AdminFeatureItemHeader from "discourse/admin/components/admin-feature-item-header";
import AdminFeatureSectionPage from "discourse/admin/components/admin-feature-section-page";
import { headerActionComponentForPlugin } from "discourse/lib/admin-plugin-header-actions";

export default <template>
  {{#if @model.page}}
    <AdminFeatureSectionPage @page={{@model.page}} />
  {{else}}
    <div class="admin-feature-item" data-feature-id={{@model.item.id}}>
      <AdminFeatureItemHeader
        @breadcrumbs={{@model.breadcrumbs}}
        @headerActionComponent={{headerActionComponentForPlugin
          @model.item.plugin
        }}
        @item={{@model.item}}
      />

      {{outlet}}
    </div>
  {{/if}}
</template>
