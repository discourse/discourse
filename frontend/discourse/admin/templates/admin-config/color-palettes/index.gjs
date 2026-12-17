import ColorPalettes from "discourse/admin/components/admin-config-areas/color-palettes";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import DPageHeader from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";

export default <template>
  <DPageHeader @hideTabs={{true}}>
    <:breadcrumbs>
      <DBreadcrumbsItem @label={{i18n "admin_title"}} @path="/admin" />
      <DBreadcrumbsItem
        @label={{i18n "admin.config.color_palettes.title"}}
        @path="/admin/config/colors"
      />
    </:breadcrumbs>
  </DPageHeader>

  <ColorPalettes @controller={{@controller}} />
</template>
