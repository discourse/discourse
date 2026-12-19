import ColorPalettes from "discourse/admin/components/admin-config-areas/color-palettes";
import AdminPageBreadcrumbs from "discourse/admin/components/admin-page-breadcrumbs";
import DPageHeader from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";

export default <template>
  <DPageHeader @hideTabs={{true}}>
    <:breadcrumbs>
      <AdminPageBreadcrumbs
        @label={{i18n "admin.config.color_palettes.title"}}
        @path="/admin/config/colors"
      />
    </:breadcrumbs>
  </DPageHeader>

  <ColorPalettes @palettes={{@controller.palettes}} />
</template>
