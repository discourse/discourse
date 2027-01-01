import AdminDetailPage from "discourse/admin/components/admin-detail-page";
import AdminFlagsForm from "discourse/admin/components/admin-flags-form";

export default <template>
  <AdminDetailPage @className="admin-flags">
    <AdminFlagsForm @flag={{@model}} />
  </AdminDetailPage>
</template>
