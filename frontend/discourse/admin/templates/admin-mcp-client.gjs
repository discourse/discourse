import AdminDetailPage from "discourse/admin/components/admin-detail-page";
import AdminMcp from "discourse/admin/components/admin-mcp";

export default <template>
  <AdminDetailPage @className="admin-mcp">
    <AdminMcp @model={{@model}} @section="client-detail" />
  </AdminDetailPage>
</template>
