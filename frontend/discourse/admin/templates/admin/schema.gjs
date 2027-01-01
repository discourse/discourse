import AdminDetailPage from "discourse/admin/components/admin-detail-page";
import Editor from "discourse/admin/components/schema-setting/editor";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

export default <template>
  <AdminDetailPage>
    <div class="customize-show-schema__header row">
      <a class="btn btn-transparent back-button" href={{@model.goBackUrl}}>
        {{dIcon "chevron-left"}}
        {{i18n "back_button"}}
      </a>
      <h2>
        {{i18n
          "admin.customize.schema.title"
          (hash name=@model.setting.humanized_name)
        }}
      </h2>
    </div>

    <Editor
      @id={{@model.settingName}}
      @routeToRedirect={{@model.goBackUrl}}
      @schema={{@model.setting.schema}}
      @setting={{@model.setting}}
    />
  </AdminDetailPage>
</template>
