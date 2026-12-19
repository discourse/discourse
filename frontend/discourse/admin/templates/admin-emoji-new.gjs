import EmojisNew from "discourse/admin/components/admin-config-areas/emojis-new";
import AdminDetailPage from "discourse/admin/components/admin-detail-page";

export default <template>
  <AdminDetailPage @className="admin-emoji">
    <EmojisNew />
  </AdminDetailPage>
</template>
