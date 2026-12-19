import AdminDetailPage from "discourse/admin/components/admin-detail-page";
import AdminPermalinkForm from "discourse/admin/components/admin-permalink-form";

export default <template>
  <AdminDetailPage @className="admin-permalinks">
    <AdminPermalinkForm @permalink={{@controller.model}} />
  </AdminDetailPage>
</template>
