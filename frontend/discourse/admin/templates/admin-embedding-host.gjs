import AdminDetailPage from "discourse/admin/components/admin-detail-page";
import AdminEmbeddingHostForm from "discourse/admin/components/admin-embedding-host-form";

export default <template>
  <AdminDetailPage @className="admin-embedding">
    <AdminEmbeddingHostForm @host={{@controller.model}} />
  </AdminDetailPage>
</template>
