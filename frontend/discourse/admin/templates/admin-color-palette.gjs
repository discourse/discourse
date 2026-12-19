import ColorPalette from "discourse/admin/components/admin-config-areas/color-palette";
import AdminDetailPage from "discourse/admin/components/admin-detail-page";

export default <template>
  <AdminDetailPage @className="admin-config color-palettes">
    {{#each (array @model) as |colorPalette|}}
      <ColorPalette @colorPalette={{colorPalette}} />
    {{/each}}
  </AdminDetailPage>
</template>
