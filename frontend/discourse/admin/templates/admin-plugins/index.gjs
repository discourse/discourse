import { concat } from "@ember/helper";
import { trustHTML } from "@ember/template";
import AdminConfigAreasPlugins from "discourse/admin/components/admin-config-areas/plugins";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import DPageHeader from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";

export default <template>
  <div class="admin-plugins-list-container">

    <DPageHeader
      @descriptionLabel={{trustHTML
        (concat
          (i18n "admin.config.plugins.header_description")
          '<a class="admin-plugins-howto" href="https://meta.discourse.org/t/install-a-plugin/19157">'
          (i18n "admin.plugins.howto")
          "</a>"
        )
      }}
      @hideTabs={{true}}
      @titleLabel={{i18n "admin.config.plugins.title"}}
    >
      <:breadcrumbs>
        <DBreadcrumbsItem @label={{i18n "admin_title"}} @path="/admin" />
        <DBreadcrumbsItem
          @label={{i18n "admin.plugins.title"}}
          @path="/admin/plugins"
        />
      </:breadcrumbs>
    </DPageHeader>

    <AdminConfigAreasPlugins @plugins={{@controller.model}} />
  </div>
</template>
