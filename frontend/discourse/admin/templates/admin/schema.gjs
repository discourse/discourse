import AdminDetailBreadcrumbs from "discourse/admin/components/admin-detail-breadcrumbs";
import Editor from "discourse/admin/components/schema-setting/editor";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

export default <template>
  <AdminDetailBreadcrumbs />
  <div class="customize-show-schema__header row">
    <a href={{@model.goBackUrl}}>
      {{dIcon "arrow-left"}}
    </a>
    <h2>
      {{i18n "admin.customize.schema.title" (hash name=@model.heading)}}
    </h2>
  </div>

  <Editor
    @id={{@model.settingName}}
    @routeToRedirect={{@model.goBackUrl}}
    @schema={{@model.setting.schema}}
    @setting={{@model.setting}}
  />
</template>
