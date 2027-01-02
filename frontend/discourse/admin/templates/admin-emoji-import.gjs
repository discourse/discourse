import EmojisImport from "discourse/admin/components/admin-config-areas/emojis-import";
import AdminDetailPage from "discourse/admin/components/admin-detail-page";

export default <template>
  <AdminDetailPage @className="admin-emoji">
    <EmojisImport />
  </AdminDetailPage>
</template>
